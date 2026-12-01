import ReedSolomon

## A QR code symbol: byte mode, error correction level M, versions 1 to 10
## (up to 213 bytes of text).
##
## Two simplifications compared to a full encoder: the text is always encoded
## in byte mode, and mask pattern 0 is always used instead of scoring all
## eight. Both produce valid symbols, just not always the smallest or most
## evenly balanced one.
QrCode :: { size : U64, modules : List(Bool) }.{
	encode : Str -> Try(QrCode, [TooLong(U64)])
	encode = |text| {
		data = text.to_utf8()
		version = versions.find_first(|candidate| byte_capacity(candidate) >= data.len()) ? |_| TooLong(data.len())
		codewords = interleave(version, data_codewords(version, data))
		grid =
			blank(version.number * 4 + 17)
				|> draw_function_patterns(version)
				|> draw_codewords(codewords)
				|> apply_mask

		Ok({ size: grid.size, modules: grid.dark })
	}

	## The modules row by row, top to bottom. `True` is a dark module.
	rows : QrCode -> List(List(Bool))
	rows = |code| code.modules.chunks_of(code.size)
}

# Versions

Version : {
	number : U64,
	total_codewords : U64,
	ec_per_block : U64,
	blocks : U64,
	alignment : List(U64),
}

## Level M parameters from the QR code specification (ISO/IEC 18004, tables 9 and E.1).
versions : List(Version)
versions = [
	{ number: 1, total_codewords: 26, ec_per_block: 10, blocks: 1, alignment: [] },
	{ number: 2, total_codewords: 44, ec_per_block: 16, blocks: 1, alignment: [6, 18] },
	{ number: 3, total_codewords: 70, ec_per_block: 26, blocks: 1, alignment: [6, 22] },
	{ number: 4, total_codewords: 100, ec_per_block: 18, blocks: 2, alignment: [6, 26] },
	{ number: 5, total_codewords: 134, ec_per_block: 24, blocks: 2, alignment: [6, 30] },
	{ number: 6, total_codewords: 172, ec_per_block: 16, blocks: 4, alignment: [6, 34] },
	{ number: 7, total_codewords: 196, ec_per_block: 18, blocks: 4, alignment: [6, 22, 38] },
	{ number: 8, total_codewords: 242, ec_per_block: 22, blocks: 4, alignment: [6, 24, 42] },
	{ number: 9, total_codewords: 292, ec_per_block: 22, blocks: 5, alignment: [6, 26, 46] },
	{ number: 10, total_codewords: 346, ec_per_block: 26, blocks: 5, alignment: [6, 28, 50] },
]

data_capacity : Version -> U64
data_capacity = |version| version.total_codewords - version.ec_per_block * version.blocks

## Width of the byte count field, which grows at version 10.
count_bits : Version -> U64
count_bits = |version| if version.number < 10 { 8 } else { 16 }

## How many text bytes fit after the 4-bit mode indicator and the byte count.
byte_capacity : Version -> U64
byte_capacity = |version| (data_capacity(version) * 8 - 4 - count_bits(version)) // 8

# Codewords

## The data codewords: mode, length, text, terminator, then padding up to capacity.
data_codewords : Version, List(U8) -> List(U8)
data_codewords = |version, data| {
	capacity = data_capacity(version)
	byte_mode = bits_of(0b0100, 4)
	length = bits_of(data.len(), count_bits(version))
	payload = data.join_map(|byte| bits_of(byte.to_u64(), 8))
	bits = byte_mode.concat(length).concat(payload)

	terminator_len = (capacity * 8 - bits.len()).min(4)
	terminated = bits.concat(List.repeat(False, terminator_len))
	aligned = terminated.concat(List.repeat(False, (8 - terminated.len() % 8) % 8))
	bytes = aligned.chunks_of(8).map(byte_of)

	pad_count = capacity - bytes.len()
	padding = List.repeat([0xEC, 0x11], pad_count // 2 + 1).join().take_first(pad_count)

	bytes.concat(padding)
}

## Split the data into blocks, add error correction to each, and interleave them:
## first every block's data column by column, then every block's error correction.
interleave : Version, List(U8) -> List(U8)
interleave = |version, data| {
	short_len = version.total_codewords // version.blocks - version.ec_per_block
	long_blocks = version.total_codewords % version.blocks
	short_total = (version.blocks - long_blocks) * short_len
	data_blocks = data.take_first(short_total).chunks_of(short_len).concat(data.drop_first(short_total).chunks_of(short_len + 1))

	generator = ReedSolomon.generator(version.ec_per_block)
	ec_blocks = data_blocks.map(|block| ReedSolomon.remainder(block, generator))

	columns(data_blocks).concat(columns(ec_blocks))
}

## Read blocks column by column, skipping blocks that are too short for a column.
columns : List(List(U8)) -> List(U8)
columns = |blocks| {
	longest = blocks.map(|block| block.len()).max() ?? 0
	var $bytes = []
	var $column = 0

	while $column < longest {
		for block in blocks {
			match block.get($column) {
				Ok(byte) => {
					$bytes = $bytes.append(byte)
				}
				Err(OutOfBounds) => {}
			}
		}
		$column = $column + 1
	}

	$bytes
}

## The lowest `count` bits of `value`, most significant first.
bits_of : U64, U64 -> List(Bool)
bits_of = |value, count| {
	var $bits = []
	var $remaining = count

	while $remaining > 0 {
		$remaining = $remaining - 1
		$bits = $bits.append(value.shr_zf_wrap($remaining.to_u8_wrap()).bitwise_and(1) == 1)
	}

	$bits
}

byte_of : List(Bool) -> U8
byte_of = |bits| bits.fold(0, |byte, bit| byte.shl_wrap(1).bitwise_or(if (bit) 1 else 0))

# Drawing
#
# The grid tracks which modules are "function" modules (finders, timing,
# format information...). Those are reserved: data and masking skip them.

Grid : { size : U64, dark : List(Bool), reserved : List(Bool) }

blank : U64 -> Grid
blank = |size| {
	size,
	dark: List.repeat(False, size * size),
	reserved: List.repeat(False, size * size),
}

set_function : Grid, U64, U64, Bool -> Grid
set_function = |grid, row, column, is_dark| {
	index = row * grid.size + column

	{
		..grid,
		dark: grid.dark.set(index, is_dark) ?? grid.dark,
		reserved: grid.reserved.set(index, True) ?? grid.reserved,
	}
}

## Set every function module in an inclusive range of rows and columns.
fill : Grid, (U64, U64), (U64, U64), (U64, U64 -> Bool) -> Grid
fill = |grid, (first_row, last_row), (first_column, last_column), is_dark| {
	var $grid = grid
	var $row = first_row

	while $row <= last_row {
		var $column = first_column
		while $column <= last_column {
			$grid = set_function($grid, $row, $column, is_dark($row, $column))
			$column = $column + 1
		}
		$row = $row + 1
	}

	$grid
}

draw_function_patterns : Grid, Version -> Grid
draw_function_patterns = |grid, version| {
	last = grid.size - 1

	grid
		|> fill((6, 6), (8, last - 8), |_, column| column % 2 == 0)
		|> fill((8, last - 8), (6, 6), |row, _| row % 2 == 0)
		|> draw_finder(3, 3)
		|> draw_finder(3, last - 3)
		|> draw_finder(last - 3, 3)
		|> draw_alignment(version.alignment)
		|> draw_format(format_bits(0))
		|> draw_version(version.number)
}

## A finder pattern centred on the given module: a 3x3 core, a light ring, a
## dark ring, and a light separator, clipped to the edges of the symbol.
draw_finder : Grid, U64, U64 -> Grid
draw_finder = |grid, center_row, center_column| {
	last = grid.size - 1
	rows = (center_row.minus_saturated(4), (center_row + 4).min(last))
	column_range = (center_column.minus_saturated(4), (center_column + 4).min(last))

	fill(
		grid,
		rows,
		column_range,
		|row, column| {
			distance = row.abs_diff(center_row).max(column.abs_diff(center_column))
			distance <= 3 and distance != 2
		},
	)
}

## 5x5 alignment patterns on every combination of centres, except where the finders are.
draw_alignment : Grid, List(U64) -> Grid
draw_alignment = |grid, centers| {
	first = centers.first() ?? 0
	last = centers.last() ?? 0

	centers
		.join_map(|row| centers.map(|column| (row, column)))
		.drop_if(|(row, column)| (row == first and column == first) or (row == first and column == last) or (row == last and column == first))
		.fold(
			grid,
			|acc, (center_row, center_column)|
				fill(
					acc,
					(center_row - 2, center_row + 2),
					(center_column - 2, center_column + 2),
					|row, column| row.abs_diff(center_row).max(column.abs_diff(center_column)) != 1,
				),
		)
}

## The 15 format bits for level M and a mask pattern: two level bits (00 for M),
## three mask bits, ten BCH check bits, all XORed with a fixed pattern.
format_bits : U32 -> U32
format_bits = |mask| mask.shl_wrap(10).bitwise_or(bch_remainder(mask, 0x537, 10)).bitwise_xor(0x5412)

## Both copies of the format bits, next to the finders, plus the always-dark module.
draw_format : Grid, U32 -> Grid
draw_format = |grid, bits| {
	size = grid.size
	# Bit 0 to bit 14 around the top-left finder, as (row, column), stepping over the timing patterns.
	first_copy = [
		(0, 8), (1, 8), (2, 8), (3, 8), (4, 8), (5, 8), (7, 8), (8, 8),
		(8, 7), (8, 5), (8, 4), (8, 3), (8, 2), (8, 1), (8, 0),
	]
	var $grid = grid
	var $bit = 0

	while $bit < 15 {
		is_dark = bit_at(bits, $bit)
		(row, column) = first_copy.get($bit) ?? (8, 8)
		$grid = set_function($grid, row, column, is_dark)
		# The second copy is split between the top-right and bottom-left finders.
		$grid = if $bit < 8 {
			set_function($grid, 8, size - 1 - $bit, is_dark)
		} else {
			set_function($grid, size - 15 + $bit, 8, is_dark)
		}
		$bit = $bit + 1
	}

	set_function($grid, size - 8, 8, True)
}

## Versions 7 and up carry their number twice, in 6x3 blocks beside two finders.
draw_version : Grid, U64 -> Grid
draw_version = |grid, number| {
	if number < 7 {
		grid
	} else {
		version_bits = number.to_u32_wrap()
		bits = version_bits.shl_wrap(12).bitwise_or(bch_remainder(version_bits, 0x1F25, 12))
		var $grid = grid
		var $bit = 0

		while $bit < 18 {
			is_dark = bit_at(bits, $bit)
			near = $bit // 3
			far = grid.size - 11 + $bit % 3
			$grid = set_function($grid, near, far, is_dark)
			$grid = set_function($grid, far, near, is_dark)
			$bit = $bit + 1
		}

		$grid
	}
}

## The remainder of `data * x^degree` divided by `generator`, over GF(2).
bch_remainder : U32, U32, U8 -> U32
bch_remainder = |data, generator, degree| {
	var $remainder = data
	var $step = 0

	while $step < degree {
		shifted = $remainder.shl_wrap(1)
		$remainder = if $remainder.shr_zf_wrap(degree - 1) == 1 { shifted.bitwise_xor(generator) } else { shifted }
		$step = $step + 1
	}

	$remainder
}

bit_at : U32, U64 -> Bool
bit_at = |bits, index| bits.shr_zf_wrap(index.to_u8_wrap()).bitwise_and(1) == 1

## Lay the codeword bits into the free modules: two columns at a time from the
## right edge, snaking up and down, skipping the vertical timing column.
draw_codewords : Grid, List(U8) -> Grid
draw_codewords = |grid, codewords| {
	bits = codewords.join_map(|byte| bits_of(byte.to_u64(), 8))
	size = grid.size
	var $dark = grid.dark
	var $next_bit = 0
	var $strip = 0

	while $strip < (size - 1) // 2 {
		leftmost_free = size - 1 - 2 * $strip
		right = if leftmost_free <= 6 { leftmost_free - 1 } else { leftmost_free }
		is_upward = $strip % 2 == 0
		var $step = 0

		while $step < size {
			row = if is_upward { size - 1 - $step } else { $step }
			for column in [right, right - 1] {
				index = row * size + column
				is_reserved = grid.reserved.get(index) ?? True
				if !is_reserved and $next_bit < bits.len() {
					$dark = $dark.set(index, bits.get($next_bit) ?? False) ?? $dark
					$next_bit = $next_bit + 1
				}
			}
			$step = $step + 1
		}
		$strip = $strip + 1
	}

	{ ..grid, dark: $dark }
}

## Mask pattern 0: flip every data module where row + column is even.
apply_mask : Grid -> Grid
apply_mask = |grid| {
	dark = grid.dark.map_with_index(
		|is_dark, index| {
			is_reserved = grid.reserved.get(index) ?? True
			is_masked = (index // grid.size + index % grid.size) % 2 == 0
			if !is_reserved and is_masked { !is_dark } else { is_dark }
		},
	)

	{ ..grid, dark }
}

# Tests

expect format_bits(0) == 0b101010000010010
expect format_bits(1) == 0b101000100100101
expect bch_remainder(7, 0x1F25, 12) == 0b110010010100
expect byte_capacity({ number: 1, total_codewords: 26, ec_per_block: 10, blocks: 1, alignment: [] }) == 14
expect bits_of(0b0100, 4) == [False, True, False, False]
expect byte_of([True, False, False, False, False, False, False, True]) == 0x81

# "hello" in byte mode: mode 0100, length 00000101, the text, a terminator, then pad bytes.
expect {
	version = { number: 1, total_codewords: 26, ec_per_block: 10, blocks: 1, alignment: [] }
	data_codewords(version, "hello".to_utf8()) == [0x40, 0x56, 0x86, 0x56, 0xC6, 0xC6, 0xF0, 0xEC, 0x11, 0xEC, 0x11, 0xEC, 0x11, 0xEC, 0x11, 0xEC]
}

expect {
	code = QrCode.encode("hello")?
	rows = code.rows()
	top_row = rows.first() ?? []
	# Version 1 is 21x21, and its top row starts with the 7 dark modules of a finder.
	rows.len() == 21 and top_row.take_first(8) == [True, True, True, True, True, True, True, False]
}

expect QrCode.encode("x".repeat(213)).map_ok(|code| code.rows().len()) == Ok(57)
expect QrCode.encode("x".repeat(214)).map_ok(|code| code.rows().len()) == Err(TooLong(214))
