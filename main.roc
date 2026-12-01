## `ms`: a collection of small developer utilities.
##
## This file is the edge of the program. It hands the arguments to the command
## registry and turns whatever error tag comes back into a message on stderr
## and an exit code. Nothing below this file prints errors or exits.
app [main!] {
	http: "https://github.com/roc-lang/http/releases/download/1.0.0/6ZUwqYhCS8PU9Mo6MF7oV82ET2o7KYb57CLKDq4cq4sS.tar.zst",
	pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst",
	roc: "0.1.0",
}

import pf.OsStr
import pf.Stderr
import Cli/Args as Args
import Commands/Registry as Registry

main! : List(OsStr) => Try({}, [Exit(I32)])
main! = |os_args| {
	match run!(os_args) {
		Ok({}) => Ok({})
		Err(Exit(code)) => Err(Exit(code))
		# Ctrl+C, reported the way shells expect.
		Err(Interrupted) => Err(Exit(130))
		# Nobody is reading our output any more (`ms tree | head`).
		Err(StdoutErr(BrokenPipe)) => Ok({})
		Err(Usage(usage)) => {
			_ = Stderr.line!("Usage: ${usage}")
			Err(Exit(2))
		}
		Err(UnknownCommand(name)) => {
			_ = Stderr.line!("Unknown command: ${name}\nRun 'ms --help' to list the commands.")
			Err(Exit(2))
		}
		Err(InvalidInput(reason)) => fail!("Invalid input: ${reason}")
		Err(IoError(reason)) => fail!("I/O error: ${reason}")
		Err(InvalidJson(reason)) => fail!("JSON error: ${reason}")
		Err(InvalidPattern(reason)) => fail!("Regex error: ${reason}")
		Err(ParseError(reason)) => fail!("Parse error: ${reason}")
		Err(DatabaseError(reason)) => fail!("Database error: ${reason}")
		Err(HttpError(reason)) => fail!("HTTP error: ${reason}")
		Err(Failed(reason)) => fail!(reason)
		Err(other) => fail!(Str.inspect(other))
	}
}

run! : List(OsStr) => Try({}, _)
run! = |os_args| {
	args = Args.decode(os_args)?
	Registry.run!(args)
}

fail! : Str => Try({}, [Exit(I32)])
fail! = |message| {
	_ = Stderr.line!("Error: ${message}")
	Err(Exit(1))
}
