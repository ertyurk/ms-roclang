import Ascii
import Utf8

## Standard (RFC 4648) Base64 with padding, plus the URL-safe variant JWTs use.
Base64 :: [].{
	encode : List(U8) -> Str
	encode = |bytes| Str.from_utf8_lossy(bytes.chunks_of(3).join_map(encode_group))

	## Decode Base64 text. Whitespace is ignored and missing padding is tolerated.
	decode : Str -> Try(List(U8), [InvalidCharacter(Str), TooMuchPadding])
	decode = |text| {
		symbols = text.to_utf8().drop_if(Ascii.is_whitespace)
		padding = symbols.rev().find_first_index(|symbol| symbol != '=') ?? symbols.len()

		match Utf8.chars(text).find_first(|char| !is_allowed(char)) {
			Ok(char) => Err(InvalidCharacter(char))
			Err(NotFound) =>
				if padding > 2 {
					Err(TooMuchPadding)
				} else {
					Ok(symbols.chunks_of(4).join_map(decode_group))
				}
		}
	}

	## Decode the URL-safe alphabet (`-` and `_`), with or without padding.
	decode_url : Str -> Try(List(U8), [InvalidCharacter(Str), TooMuchPadding])
	decode_url = |text| decode(text.replace_each("-", "+").replace_each("_", "/"))
}

alphabet : List(U8)
alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/".to_utf8()

## Up to three bytes become four symbols; missing bytes are shown as `=`.
encode_group : List(U8) -> List(U8)
encode_group = |group| {
	byte = |index| (group.get(index) ?? 0).to_u32()
	bits = byte(0).shl_wrap(16).bitwise_or(byte(1).shl_wrap(8)).bitwise_or(byte(2))

	[
		symbol(bits.shr_zf_wrap(18)),
		symbol(bits.shr_zf_wrap(12)),
		if group.len() > 1 { symbol(bits.shr_zf_wrap(6)) } else { '=' },
		if group.len() > 2 { symbol(bits) } else { '=' },
	]
}

## Up to four symbols become three bytes; everything from the first `=` on is dropped.
decode_group : List(U8) -> List(U8)
decode_group = |group| {
	data = match group.find_first_index(|item| item == '=') {
		Ok(index) => group.take_first(index)
		Err(NotFound) => group
	}
	sextet = |index| match data.get(index) {
		Ok(item) => symbol_value(item)
		Err(OutOfBounds) => 0
	}
	bits = sextet(0).shl_wrap(18).bitwise_or(sextet(1).shl_wrap(12)).bitwise_or(sextet(2).shl_wrap(6)).bitwise_or(sextet(3))
	bytes = [bits.shr_zf_wrap(16).to_u8_wrap(), bits.shr_zf_wrap(8).to_u8_wrap(), bits.to_u8_wrap()]

	match data.len() {
		0 => []
		1 | 2 => bytes.take_first(1)
		3 => bytes.take_first(2)
		_ => bytes
	}
}

symbol : U32 -> U8
symbol = |sextet| alphabet.get(sextet.bitwise_and(63).to_u64()) ?? '='

symbol_value : U8 -> U32
symbol_value = |item| {
	index = alphabet.find_first_index(|candidate| candidate == item) ?? 0
	index.to_u32_wrap()
}

is_allowed : Str -> Bool
is_allowed = |char| match char.to_utf8() {
	[byte] => byte == '=' or Ascii.is_whitespace(byte) or alphabet.contains(byte)
	_ => False
}

expect Base64.encode("hello".to_utf8()) == "aGVsbG8="
expect Base64.encode("A".to_utf8()) == "QQ=="
expect Base64.encode("AB".to_utf8()) == "QUI="
expect Base64.encode("ABC".to_utf8()) == "QUJD"
expect Base64.encode("🔥".to_utf8()) == "8J+UpQ=="
expect Base64.encode([]) == ""
expect Base64.decode("aGVsbG8=") == Ok("hello".to_utf8())
expect Base64.decode("Y2Fm\nw6k=") == Ok("café".to_utf8())
expect Base64.decode("QQ") == Ok("A".to_utf8())
expect Base64.decode("") == Ok([])
expect Base64.decode("aGVs*G8=") == Err(InvalidCharacter("*"))
expect Base64.decode("QQ===") == Err(TooMuchPadding)
expect Base64.decode_url("eyJhIjoxfQ") == Ok("{\"a\":1}".to_utf8())
