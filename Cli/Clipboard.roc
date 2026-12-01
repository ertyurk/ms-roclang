import pf.Cmd
import pf.OsStr
import pf.Stderr
import pf.Stdout

## Print a result and put it on the system clipboard.
##
## There is no clipboard API in the platform, so this pipes the text into the
## first clipboard tool it finds. When there is none, the result is still
## printed and a warning goes to stderr.
Clipboard :: [].{
	## For one-line results: `<text> (copied to clipboard)`.
	copy_and_print! : Str => Try({}, _)
	copy_and_print! = |text| match copy!(text) {
		Ok({}) => Stdout.line!("${text} (copied to clipboard)")
		Err(ClipboardUnavailable(reason)) => {
			Stderr.line!("Warning: Failed to copy to clipboard: ${reason}")?
			Stdout.line!(text)
		}
	}

	## For multi-line results: the text, then `(copied to clipboard)` on its own line.
	copy_and_print_block! : Str => Try({}, _)
	copy_and_print_block! = |text| match copy!(text) {
		Ok({}) => Stdout.line!("${text}\n(copied to clipboard)")
		Err(ClipboardUnavailable(reason)) => {
			Stderr.line!("Warning: Failed to copy to clipboard: ${reason}")?
			Stdout.line!(text)
		}
	}

	copy! : Str => Try({}, [ClipboardUnavailable(Str)])
	copy! = |text| {
		tool = find_tool!() ? |_| ClipboardUnavailable("no clipboard tool found (tried pbcopy, wl-copy, xclip, xsel)")
		arguments = tool.arguments.map(OsStr.from_str)
		result = Cmd.new(OsStr.from_str(tool.program)).args(arguments).stdin(Bytes(text.to_utf8())).run!()

		match result {
			Ok(output) => match output.status {
				Exited(0) => Ok({})
				_ => Err(ClipboardUnavailable("${tool.program} failed"))
			}
			Err(_) => Err(ClipboardUnavailable("could not run ${tool.program}"))
		}
	}
}

Tool : { program : Str, arguments : List(Str) }

## Clipboard tools in order of preference: macOS, Wayland, then X11.
tools : List(Tool)
tools = [
	{ program: "pbcopy", arguments: [] },
	{ program: "wl-copy", arguments: [] },
	{ program: "xclip", arguments: ["-selection", "clipboard"] },
	{ program: "xsel", arguments: ["--clipboard", "--input"] },
]

find_tool! : () => Try(Tool, [NotFound])
find_tool! = || {
	for tool in tools {
		if Cmd.check_available!(tool.program) {
			return Ok(tool)
		}
	}

	Err(NotFound)
}
