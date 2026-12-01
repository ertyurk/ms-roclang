import pf.Stdout
import ../Cli/Input as Input
import ../Lib/QrCode as QrCode

## `ms qr`
QrCmd :: [].{
	summary : Str
	summary = "Generate QR code as ASCII art"

	usage : Str
	usage = "ms qr [TEXT]"

	run! : List(Str) => Try({}, _)
	run! = |args| {
		text = Input.required_text!(args, "No text provided")?
		code = QrCode.encode(text) ? |_| Failed("QR code error: text is too long, the limit is 213 bytes")

		Stdout.line!(draw(code.rows()))
	}

	## Draw modules with half-block characters, two module rows per text line,
	## inside a quiet zone. Colors are inverted (dark modules are left blank)
	## so the code scans on a dark terminal background.
	draw : List(List(Bool)) -> Str
	draw = |rows| {
		width = match rows.first() {
			Ok(row) => row.len() + 2 * quiet_zone
			Err(ListWasEmpty) => 2 * quiet_zone
		}
		light_row = List.repeat(False, width)
		margin = List.repeat(False, quiet_zone)
		framed = List.repeat(light_row, quiet_zone)
			.concat(rows.map(|row| margin.concat(row).concat(margin)))
			.concat(List.repeat(light_row, quiet_zone))
		lines = framed.chunks_of(2).map(
			|pair| match pair {
				[top, bottom] => draw_line(top, bottom)
				# An odd number of rows leaves the last one without a partner.
				[top] => draw_line(top, light_row)
				_ => ""
			},
		)

		Str.join_with(lines, "\n")
	}
}

## Light modules around the symbol, which scanners need to find its edges.
quiet_zone : U64
quiet_zone = 4

draw_line : List(Bool), List(Bool) -> Str
draw_line = |top, bottom| Str.join_with(List.map2(top, bottom, half_block), "")

## One character showing two stacked modules. `True` is a dark module.
half_block : Bool, Bool -> Str
half_block = |top_is_dark, bottom_is_dark| {
	if top_is_dark and bottom_is_dark {
		" "
	} else if top_is_dark {
		"▄"
	} else if bottom_is_dark {
		"▀"
	} else {
		"█"
	}
}

expect QrCmd.draw([[True]]) == "█████████\n█████████\n████▄████\n█████████\n█████████"
expect QrCmd.draw([[True, False], [True, True]]) == "██████████\n██████████\n████ ▀████\n██████████\n██████████"
