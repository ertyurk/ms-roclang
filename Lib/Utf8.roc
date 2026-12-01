## Character-level views of UTF-8 text.
##
## A "character" here is a Unicode scalar value (what Rust calls a `char`),
## not a grapheme cluster.
Utf8 :: [].{
	## Split text into its characters, each as its own string.
	chars : Str -> List(Str)
	chars = |text| {
		bytes = text.to_utf8()
		var $pieces = []
		var $index = 0
		while $index < bytes.len() {
			width = sequence_len(bytes.get($index) ?? 0)
			$pieces = $pieces.append(Str.from_utf8_lossy(bytes.sublist({ start: $index, len: width })))
			$index = $index + width
		}
		$pieces
	}

	## Number of characters, counted as every byte that is not a continuation byte.
	char_count : Str -> U64
	char_count = |text| text.to_utf8().count_if(|byte| !is_continuation(byte))

	## Byte length of the character that starts with `lead` (1 for a stray continuation byte).
	sequence_len : U8 -> U64
	sequence_len = |lead| {
		if lead >= 0xF0 {
			4
		} else if lead >= 0xE0 {
			3
		} else if lead >= 0xC0 {
			2
		} else {
			1
		}
	}

	## The code point of a single-character string, or U+FFFD if it is not exactly one character.
	code_point : Str -> U32
	code_point = |char| match char.to_utf8() {
		[a] => a.to_u32()
		[a, b] => payload(a, 0x1F, 6).bitwise_or(payload(b, 0x3F, 0))
		[a, b, c] => payload(a, 0x0F, 12).bitwise_or(payload(b, 0x3F, 6)).bitwise_or(payload(c, 0x3F, 0))
		[a, b, c, d] =>
			payload(a, 0x07, 18)
				.bitwise_or(payload(b, 0x3F, 12))
				.bitwise_or(payload(c, 0x3F, 6))
				.bitwise_or(payload(d, 0x3F, 0))
		_ => 0xFFFD
	}

	## The UTF-8 bytes of a code point.
	encode : U32 -> List(U8)
	encode = |code_point_value| {
		if code_point_value < 0x80 {
			[code_point_value.to_u8_wrap()]
		} else if code_point_value < 0x800 {
			[lead_byte(0xC0, code_point_value, 6), continuation_byte(code_point_value, 0)]
		} else if code_point_value < 0x1_0000 {
			[
				lead_byte(0xE0, code_point_value, 12),
				continuation_byte(code_point_value, 6),
				continuation_byte(code_point_value, 0),
			]
		} else {
			[
				lead_byte(0xF0, code_point_value, 18),
				continuation_byte(code_point_value, 12),
				continuation_byte(code_point_value, 6),
				continuation_byte(code_point_value, 0),
			]
		}
	}
}

is_continuation : U8 -> Bool
is_continuation = |byte| byte.bitwise_and(0xC0) == 0x80

## The data bits of one UTF-8 byte, moved to their place in the code point.
payload : U8, U8, U8 -> U32
payload = |byte, mask, shift| byte.bitwise_and(mask).to_u32().shl_wrap(shift)

lead_byte : U8, U32, U8 -> U8
lead_byte = |marker, code_point_value, shift| marker.bitwise_or(code_point_value.shr_zf_wrap(shift).to_u8_wrap())

continuation_byte : U32, U8 -> U8
continuation_byte = |code_point_value, shift|
	code_point_value.shr_zf_wrap(shift).to_u8_wrap().bitwise_and(0x3F).bitwise_or(0x80)

expect Utf8.chars("café") == ["c", "a", "f", "é"]
expect Utf8.chars("") == []
expect Utf8.char_count("🔥🚀") == 2
expect Utf8.code_point("é") == 0xE9
expect Utf8.code_point("🔥") == 0x1F525
expect Utf8.encode(0xE9) == "é".to_utf8()
expect Utf8.encode(0x1F525) == "🔥".to_utf8()
