## Hexadecimal encoding and decoding.
Hex :: [].{
	## Two lowercase hex digits per byte.
	encode : List(U8) -> Str
	encode = |bytes|
		Str.from_utf8_lossy(bytes.join_map(|byte| [to_digit(byte.shr_zf_wrap(4)), to_digit(byte.bitwise_and(0x0F))]))

	## Lowercase hex of a number without leading zeros, e.g. `from_u32(233) == "e9"`.
	from_u32 : U32 -> Str
	from_u32 = |value| {
		digits = encode([24, 16, 8, 0].map(|shift| value.shr_zf_wrap(shift).to_u8_wrap())).to_utf8()
		leading_zeros = digits.find_first_index(|digit| digit != '0') ?? 7
		Str.from_utf8_lossy(digits.drop_first(leading_zeros))
	}

	## Decode a string made of hex digit pairs, in either case.
	decode : Str -> Try(List(U8), [InvalidHex])
	decode = |text| {
		digits = text.to_utf8()
		if digits.len() % 2 == 1 {
			Err(InvalidHex)
		} else {
			digits.chunks_of(2).map_try(|pair| match pair {
				[high, low] => decode_byte(high, low)
				_ => Err(InvalidHex)
			})
		}
	}

	## The byte written as the hex digits `high` and `low`.
	decode_byte : U8, U8 -> Try(U8, [InvalidHex])
	decode_byte = |high, low| {
		high_value = digit_value(high)?
		low_value = digit_value(low)?
		Ok(high_value * 16 + low_value)
	}

	digit_value : U8 -> Try(U8, [InvalidHex])
	digit_value = |digit| {
		if digit >= '0' and digit <= '9' {
			Ok(digit - '0')
		} else if digit >= 'a' and digit <= 'f' {
			Ok(digit - 'a' + 10)
		} else if digit >= 'A' and digit <= 'F' {
			Ok(digit - 'A' + 10)
		} else {
			Err(InvalidHex)
		}
	}
}

to_digit : U8 -> U8
to_digit = |nibble| if nibble < 10 { '0' + nibble } else { 'a' + nibble - 10 }

expect Hex.encode([0, 15, 255]) == "000fff"
expect Hex.from_u32(0xE9) == "e9"
expect Hex.from_u32(0) == "0"
expect Hex.decode("FF00a1") == Ok([255, 0, 161])
expect Hex.decode("abc") == Err(InvalidHex)
expect Hex.decode_byte('4', 'g') == Err(InvalidHex)
