import pf.OsStr

## Command-line arguments as text.
Args :: [].{
	## Decode the raw OS arguments. The platform hands them over as `OsStr`
	## because the OS does not promise they are valid UTF-8.
	decode : List(OsStr) -> Try(List(Str), [InvalidInput(Str)])
	decode = |os_args|
		os_args.map_try(
			|arg| OsStr.to_str_try(arg).map_err(|_| InvalidInput("argument is not valid UTF-8: ${OsStr.display(arg)}")),
		)
}

expect Args.decode(["hash", "héllo"]) == Ok(["hash", "héllo"])
expect Args.decode([]) == Ok([])
