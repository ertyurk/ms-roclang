import pf.Stdin

## Where commands get their text from: an argument, or else standard input.
##
## This is what lets every text command work both ways:
## `ms hash hello` and `echo hello | ms hash`.
Input :: [].{
	## The first argument, or everything on stdin without trailing whitespace.
	text! : List(Str) => Try(Str, [IoError(Str)])
	text! = |args| match args {
		[first, ..] => Ok(first)
		[] => read_stdin!()
	}

	## Like `text!`, but fail with `missing` when there is no argument and stdin is empty.
	required_text! : List(Str), Str => Try(Str, [InvalidInput(Str), IoError(Str)])
	required_text! = |args, missing| match args {
		[first, ..] => Ok(first)
		[] => {
			piped = read_stdin!()?
			if piped.is_empty() {
				Err(InvalidInput(missing))
			} else {
				Ok(piped)
			}
		}
	}
}

read_stdin! : () => Try(Str, [IoError(Str)])
read_stdin! = || {
	bytes = Stdin.read_to_end!() ? |_| IoError("could not read standard input")
	Ok(Str.from_utf8_lossy(bytes).trim_end())
}
