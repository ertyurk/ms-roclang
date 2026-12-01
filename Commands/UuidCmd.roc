import pf.Random
import pf.Utc
import ../Cli/Clipboard as Clipboard
import ../Lib/Hex as Hex

## `ms uuid`
UuidCmd :: [].{
	summary : Str
	summary = "Generate UUID (v4 or v7)"

	usage : Str
	usage = "ms uuid [v4|v7]"

	run! : List(Str) => Try({}, _)
	run! = |args| match args {
		[] | ["v4"] => {
			high = random!()?
			low = random!()?
			Clipboard.copy_and_print!(v4(high, low))
		}
		["v7"] => {
			millis = Utc.now!().to_millis_since_epoch().to_u64_wrap()
			high = random!()?
			low = random!()?
			Clipboard.copy_and_print!(v7(millis, high, low))
		}
		[_] => Err(InvalidInput("Unsupported UUID version. Use v4 or v7"))
		_ => Err(Usage(usage))
	}

	## A random UUID (RFC 9562, version 4) from 128 random bits.
	v4 : U64, U64 -> Str
	v4 = |high, low| format(mark(big_endian(high).concat(big_endian(low)), 4))

	## A time-ordered UUID (RFC 9562, version 7): a 48-bit millisecond
	## timestamp followed by random bits, so newer UUIDs sort after older ones.
	v7 : U64, U64, U64 -> Str
	v7 = |millis, high, low| {
		timestamp = big_endian(millis).drop_first(2)
		format(mark(timestamp.concat(big_endian(high).take_first(2)).concat(big_endian(low)), 7))
	}
}

random! : () => Try(U64, [Failed(Str)])
random! = || Random.seed_u64!().map_err(|_| Failed("Could not read random numbers from the operating system"))

big_endian : U64 -> List(U8)
big_endian = |number| [56, 48, 40, 32, 24, 16, 8, 0].map(|shift| number.shr_zf_wrap(shift).to_u8_wrap())

## Overwrite the bits every UUID reserves: the version in the high half of
## byte 6, and the variant (binary 10) in the top two bits of byte 8.
mark : List(U8), U8 -> List(U8)
mark = |bytes, version|
	bytes.map_with_index(
		|byte, index| match index {
			6 => byte.bitwise_and(0x0f).bitwise_or(version.shl_wrap(4))
			8 => byte.bitwise_and(0x3f).bitwise_or(0x80)
			_ => byte
		},
	)

## The 8-4-4-4-12 hex form of 16 bytes.
format : List(U8) -> Str
format = |bytes| {
	groups = [bytes.take_first(4), bytes.sublist({ start: 4, len: 2 }), bytes.sublist({ start: 6, len: 2 }), bytes.sublist({ start: 8, len: 2 }), bytes.drop_first(10)]
	Str.join_with(groups.map(Hex.encode), "-")
}

expect UuidCmd.v4(0, 0) == "00000000-0000-4000-8000-000000000000"
expect UuidCmd.v4(0xffff_ffff_ffff_ffff, 0xffff_ffff_ffff_ffff) == "ffffffff-ffff-4fff-bfff-ffffffffffff"
expect UuidCmd.v4(0x0123_4567_89ab_cdef, 0x0123_4567_89ab_cdef) == "01234567-89ab-4def-8123-456789abcdef"
expect UuidCmd.v7(0x0123_4567_89ab, 0, 0) == "01234567-89ab-7000-8000-000000000000"
expect UuidCmd.v7(0x0123_4567_89ab, 0xffff_ffff_ffff_ffff, 0xffff_ffff_ffff_ffff) == "01234567-89ab-7fff-bfff-ffffffffffff"
