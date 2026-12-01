import Hex

## MD5 (RFC 1321) in pure Roc. The builtin `Crypto` module only ships SHA-256 and BLAKE3.
##
## MD5 is broken as a cryptographic hash; it is here for checksums only.
Md5 :: [].{
	## The 16-byte digest of `message`.
	hash : List(U8) -> List(U8)
	hash = |message| {
		final = pad(message).chunks_of(64).fold(initial_state, compress)
		[final.a, final.b, final.c, final.d].join_map(little_endian_bytes)
	}

	## The digest as 32 lowercase hex digits.
	hex : List(U8) -> Str
	hex = |message| Hex.encode(hash(message))
}

State : { a : U32, b : U32, c : U32, d : U32 }

initial_state : State
initial_state = { a: 0x67452301, b: 0xefcdab89, c: 0x98badcfe, d: 0x10325476 }

## Append the 1 bit, zeros up to 56 mod 64 bytes, then the bit length as 64-bit little-endian.
pad : List(U8) -> List(U8)
pad = |message| {
	zero_count = (119 - message.len() % 64) % 64
	bit_length = message.len().times_wrap(8)
	length_bytes = [0, 8, 16, 24, 32, 40, 48, 56].map(|shift| bit_length.shr_zf_wrap(shift).to_u8_wrap())

	message.append(0x80).concat(List.repeat(0, zero_count)).concat(length_bytes)
}

## Mix one 64-byte block into the state. All additions wrap modulo 2^32.
compress : State, List(U8) -> State
compress = |state, block| {
	words = block.chunks_of(4).map(little_endian_word)
	var $a = state.a
	var $b = state.b
	var $c = state.c
	var $d = state.d
	var $step = 0

	while $step < 64 {
		{ mixed, word_index } = mix($step, $b, $c, $d)
		sum =
			$a
				.plus_wrap(mixed)
				.plus_wrap(sine_constants.get($step) ?? 0)
				.plus_wrap(words.get(word_index) ?? 0)
		next_b = $b.plus_wrap(rotate_left(sum, shift_amount($step)))

		$a = $d
		$d = $c
		$c = $b
		$b = next_b
		$step = $step + 1
	}

	{
		a: state.a.plus_wrap($a),
		b: state.b.plus_wrap($b),
		c: state.c.plus_wrap($c),
		d: state.d.plus_wrap($d),
	}
}

## The non-linear function and message word used by each of the four 16-step rounds.
mix : U64, U32, U32, U32 -> { mixed : U32, word_index : U64 }
mix = |step, b, c, d| {
	if step < 16 {
		{ mixed: b.bitwise_and(c).bitwise_or(b.bitwise_not().bitwise_and(d)), word_index: step }
	} else if step < 32 {
		{ mixed: d.bitwise_and(b).bitwise_or(d.bitwise_not().bitwise_and(c)), word_index: (5 * step + 1) % 16 }
	} else if step < 48 {
		{ mixed: b.bitwise_xor(c).bitwise_xor(d), word_index: (3 * step + 5) % 16 }
	} else {
		{ mixed: c.bitwise_xor(b.bitwise_or(d.bitwise_not())), word_index: (7 * step) % 16 }
	}
}

## Each round cycles through its own four rotation amounts.
shift_amount : U64 -> U8
shift_amount = |step| {
	amounts = [7, 12, 17, 22, 5, 9, 14, 20, 4, 11, 16, 23, 6, 10, 15, 21]
	amounts.get(step // 16 * 4 + step % 4) ?? 0
}

rotate_left : U32, U8 -> U32
rotate_left = |value, amount| value.shl_wrap(amount).bitwise_or(value.shr_zf_wrap(32 - amount))

little_endian_word : List(U8) -> U32
little_endian_word = |bytes| match bytes {
	[b0, b1, b2, b3] =>
		b0.to_u32()
			.bitwise_or(b1.to_u32().shl_wrap(8))
			.bitwise_or(b2.to_u32().shl_wrap(16))
			.bitwise_or(b3.to_u32().shl_wrap(24))
	_ => 0
}

little_endian_bytes : U32 -> List(U8)
little_endian_bytes = |word| [0, 8, 16, 24].map(|shift| word.shr_zf_wrap(shift).to_u8_wrap())

## `floor(2^32 * abs(sin(i + 1)))` for i in 0..63.
sine_constants : List(U32)
sine_constants = [
	0xd76aa478, 0xe8c7b756, 0x242070db, 0xc1bdceee,
	0xf57c0faf, 0x4787c62a, 0xa8304613, 0xfd469501,
	0x698098d8, 0x8b44f7af, 0xffff5bb1, 0x895cd7be,
	0x6b901122, 0xfd987193, 0xa679438e, 0x49b40821,
	0xf61e2562, 0xc040b340, 0x265e5a51, 0xe9b6c7aa,
	0xd62f105d, 0x02441453, 0xd8a1e681, 0xe7d3fbc8,
	0x21e1cde6, 0xc33707d6, 0xf4d50d87, 0x455a14ed,
	0xa9e3e905, 0xfcefa3f8, 0x676f02d9, 0x8d2a4c8a,
	0xfffa3942, 0x8771f681, 0x6d9d6122, 0xfde5380c,
	0xa4beea44, 0x4bdecfa9, 0xf6bb4b60, 0xbebfbc70,
	0x289b7ec6, 0xeaa127fa, 0xd4ef3085, 0x04881d05,
	0xd9d4d039, 0xe6db99e5, 0x1fa27cf8, 0xc4ac5665,
	0xf4292244, 0x432aff97, 0xab9423a7, 0xfc93a039,
	0x655b59c3, 0x8f0ccc92, 0xffeff47d, 0x85845dd1,
	0x6fa87e4f, 0xfe2ce6e0, 0xa3014314, 0x4e0811a1,
	0xf7537e82, 0xbd3af235, 0x2ad7d2bb, 0xeb86d391,
]

expect Md5.hex("".to_utf8()) == "d41d8cd98f00b204e9800998ecf8427e"
expect Md5.hex("hello".to_utf8()) == "5d41402abc4b2a76b9719d911017c592"
expect Md5.hex("The quick brown fox jumps over the lazy dog".to_utf8()) == "9e107d9d372bb6826bd81d3542a419d6"
# 64 bytes: the padding spills into a second block.
expect Md5.hex("a".repeat(64).to_utf8()) == "014842d480b571495a4a0363793f7367"
