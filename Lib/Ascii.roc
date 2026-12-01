## Byte-level ASCII classification and case mapping.
##
## Roc strings deliberately have no per-character API, so the text tools work
## on UTF-8 bytes. Bytes of multi-byte characters (0x80 and above) never match
## these predicates and pass through the case mappers unchanged.
Ascii :: [].{
	is_digit : U8 -> Bool
	is_digit = |byte| byte >= '0' and byte <= '9'

	is_upper : U8 -> Bool
	is_upper = |byte| byte >= 'A' and byte <= 'Z'

	is_lower : U8 -> Bool
	is_lower = |byte| byte >= 'a' and byte <= 'z'

	is_alpha : U8 -> Bool
	is_alpha = |byte| is_upper(byte) or is_lower(byte)

	is_alphanumeric : U8 -> Bool
	is_alphanumeric = |byte| is_alpha(byte) or is_digit(byte)

	## Space, tab, newline, carriage return, vertical tab or form feed.
	is_whitespace : U8 -> Bool
	is_whitespace = |byte| match byte {
		' ' | '\t' | '\n' | '\r' | 0x0B | 0x0C => True
		_ => False
	}

	to_upper : U8 -> U8
	to_upper = |byte| if is_lower(byte) { byte - 32 } else { byte }

	to_lower : U8 -> U8
	to_lower = |byte| if is_upper(byte) { byte + 32 } else { byte }
}

expect Ascii.is_digit('7') and !Ascii.is_digit('a')
expect Ascii.is_alphanumeric('z') and !Ascii.is_alphanumeric('-')
expect Ascii.is_whitespace('\n') and !Ascii.is_whitespace('_')
expect Ascii.to_upper('q') == 'Q'
expect Ascii.to_lower('Q') == 'q'
expect Ascii.to_upper('1') == '1'
