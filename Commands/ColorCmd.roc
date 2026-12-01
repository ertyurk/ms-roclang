import ../Cli/Clipboard as Clipboard
import ../Lib/Hex as Hex

## `ms color`
ColorCmd :: [].{
	summary : Str
	summary = "Convert colors between hex/rgb/hsl formats"

	usage : Str
	usage = "ms color <VALUE> [hex|rgb|hsl]"

	run! : List(Str) => Try({}, _)
	run! = |args| match args {
		[value] => {
			converted = convert(value, "all")?
			Clipboard.copy_and_print_block!(converted)
		}
		[value, format] => {
			converted = convert(value, format)?
			Clipboard.copy_and_print_block!(converted)
		}
		_ => Err(Usage(usage))
	}

	## Read a color in any supported notation and write it in `format`.
	## Any format other than `hex`, `rgb` or `hsl` lists all three.
	convert : Str, Str -> Try(Str, [InvalidInput(Str)])
	convert = |value, format| {
		color = parse(value.trim()) ? |_| InvalidInput("Invalid color format. Use hex (#ff0000), rgb (255,0,0), or hsl (0,100%,50%)")

		match format {
			"hex" => Ok(to_hex(color))
			"rgb" => Ok(to_rgb(color))
			"hsl" => Ok(to_hsl(color))
			_ => Ok("HEX: ${to_hex(color)}\nRGB: ${to_rgb(color)}\nHSL: ${to_hsl(color)}")
		}
	}
}

Rgb : { r : U8, g : U8, b : U8 }

# Parsing

parse : Str -> Try(Rgb, [InvalidColor])
parse = |text| parse_hex(text).on_err(|_| parse_rgb(text)).on_err(|_| parse_hsl(text))

## `#ff0000` or `ff0000`
parse_hex : Str -> Try(Rgb, [InvalidColor])
parse_hex = |text| match Hex.decode(text.drop_prefix("#")) {
	Ok([r, g, b]) => Ok({ r, g, b })
	_ => Err(InvalidColor)
}

## `rgb(255,0,0)` or `255,0,0`
parse_rgb : Str -> Try(Rgb, [InvalidColor])
parse_rgb = |text| {
	components = match text {
		"rgb(${inner})" => inner
		bare => bare
	}

	match components.split_on(",").map_try(|part| U8.from_str(part.trim())) {
		Ok([r, g, b]) => Ok({ r, g, b })
		_ => Err(InvalidColor)
	}
}

## `hsl(0,100%,50%)`
parse_hsl : Str -> Try(Rgb, [InvalidColor])
parse_hsl = |text| match text {
	"hsl(${inner})" => match inner.split_on(",").map(|part| part.trim().drop_suffix("%")) {
		[hue_text, saturation_text, lightness_text] => {
			hue = Dec.from_str(hue_text) ? |_| InvalidColor
			saturation = Dec.from_str(saturation_text) ? |_| InvalidColor
			lightness = Dec.from_str(lightness_text) ? |_| InvalidColor

			Ok(from_hsl(hue, saturation, lightness))
		}
		_ => Err(InvalidColor)
	}
	_ => Err(InvalidColor)
}

# Formatting

to_hex : Rgb -> Str
to_hex = |{ r, g, b }| "#${Hex.encode([r, g, b])}"

to_rgb : Rgb -> Str
to_rgb = |{ r, g, b }| "rgb(${r.to_str()},${g.to_str()},${b.to_str()})"

to_hsl : Rgb -> Str
to_hsl = |color| {
	{ hue, saturation, lightness } = hsl_of(color)
	"hsl(${rounded(hue)},${rounded(saturation)}%,${rounded(lightness)}%)"
}

rounded : Dec -> Str
rounded = |value| value.round_to_i128().to_str()

# Color space conversion
#
# Hue is in degrees, saturation and lightness in percent. The math uses Dec,
# Roc's fixed-point decimal type, so there is no binary float rounding.

hsl_of : Rgb -> { hue : Dec, saturation : Dec, lightness : Dec }
hsl_of = |color| {
	r = color.r.to_dec() / 255
	g = color.g.to_dec() / 255
	b = color.b.to_dec() / 255
	highest = r.max(g).max(b)
	lowest = r.min(g).min(b)
	spread = highest - lowest
	lightness = (highest + lowest) / 2

	if spread == 0 {
		{ hue: 0, saturation: 0, lightness: lightness * 100 }
	} else {
		saturation = if lightness < 0.5 { spread / (highest + lowest) } else { spread / (2 - highest - lowest) }
		sextant = if highest == r {
			wrap = if g < b { 6 } else { 0 }
			(g - b) / spread + wrap
		} else if highest == g {
			(b - r) / spread + 2
		} else {
			(r - g) / spread + 4
		}

		{ hue: sextant * 60, saturation: saturation * 100, lightness: lightness * 100 }
	}
}

from_hsl : Dec, Dec, Dec -> Rgb
from_hsl = |hue_degrees, saturation_percent, lightness_percent| {
	hue = hue_degrees / 360
	saturation = saturation_percent / 100
	lightness = lightness_percent / 100

	if saturation == 0 {
		gray = channel(lightness)
		{ r: gray, g: gray, b: gray }
	} else {
		upper = if lightness < 0.5 { lightness * (1 + saturation) } else { lightness + saturation - lightness * saturation }
		lower = 2 * lightness - upper
		third = 1.0 / 3.0

		{
			r: channel(hue_to_level(lower, upper, hue + third)),
			g: channel(hue_to_level(lower, upper, hue)),
			b: channel(hue_to_level(lower, upper, hue - third)),
		}
	}
}

## The level of one channel, given where its hue sits on the color wheel (0 to 1).
hue_to_level : Dec, Dec, Dec -> Dec
hue_to_level = |lower, upper, position| {
	turn = if position < 0 {
		position + 1
	} else if position > 1 {
		position - 1
	} else {
		position
	}

	if turn < 1.0 / 6.0 {
		lower + (upper - lower) * 6 * turn
	} else if turn < 1.0 / 2.0 {
		upper
	} else if turn < 2.0 / 3.0 {
		lower + (upper - lower) * (2.0 / 3.0 - turn) * 6
	} else {
		lower
	}
}

## A level between 0 and 1 as a channel value between 0 and 255.
channel : Dec -> U8
channel = |level| {
	scaled = level.max(0).min(1) * 255
	scaled.round_to_u8_try() ?? 255
}

expect ColorCmd.convert("#ff0000", "rgb") == Ok("rgb(255,0,0)")
expect ColorCmd.convert("#ff0000", "hsl") == Ok("hsl(0,100%,50%)")
expect ColorCmd.convert("00ff00", "hsl") == Ok("hsl(120,100%,50%)")
expect ColorCmd.convert("rgb(0, 0, 255)", "hex") == Ok("#0000ff")
expect ColorCmd.convert("255,255,255", "hsl") == Ok("hsl(0,0%,100%)")
expect ColorCmd.convert("hsl(0,100%,50%)", "hex") == Ok("#ff0000")
expect ColorCmd.convert("hsl(120,100%,50%)", "rgb") == Ok("rgb(0,255,0)")
expect ColorCmd.convert("hsl(0,0%,50%)", "hex") == Ok("#808080")
expect ColorCmd.convert(" #000000 ", "all") == Ok("HEX: #000000\nRGB: rgb(0,0,0)\nHSL: hsl(0,0%,0%)")
expect ColorCmd.convert("not a color", "hex") == Err(InvalidInput("Invalid color format. Use hex (#ff0000), rgb (255,0,0), or hsl (0,100%,50%)"))
expect ColorCmd.convert("rgb(256,0,0)", "hex") == Err(InvalidInput("Invalid color format. Use hex (#ff0000), rgb (255,0,0), or hsl (0,100%,50%)"))
