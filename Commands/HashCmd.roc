import ../Cli/Clipboard as Clipboard
import ../Cli/Input as Input
import ../Lib/Digest as Digest

## `ms hash`
HashCmd :: [].{
	summary : Str
	summary = "Generate hash for text (MD5/SHA256)"

	usage : Str
	usage = "ms hash [TEXT] [md5|sha256]"

	run! : List(Str) => Try({}, _)
	run! = |args| match args {
		[] | [_] => hash!(args, "sha256")
		[_, algorithm] => hash!(args, algorithm)
		_ => Err(Usage(usage))
	}

	## Lowercase hex digest of the text's UTF-8 bytes.
	digest : Str, Str -> Try(Str, [InvalidInput(Str)])
	digest = |algorithm, text|
		Digest.hex(algorithm, text.to_utf8()).map_err(|_| InvalidInput("Unsupported algorithm. Use 'md5' or 'sha256'"))
}

hash! : List(Str), Str => Try({}, _)
hash! = |args, algorithm| {
	text = Input.required_text!(args, "No text provided")?
	hex = HashCmd.digest(algorithm, text)?
	Clipboard.copy_and_print!(hex)
}

expect HashCmd.digest("md5", "hello") == Ok("5d41402abc4b2a76b9719d911017c592")
expect HashCmd.digest("sha256", "hello") == Ok("2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824")
expect HashCmd.digest("SHA256", "") == Ok("e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
expect HashCmd.digest("sha1", "hello") == Err(InvalidInput("Unsupported algorithm. Use 'md5' or 'sha256'"))
