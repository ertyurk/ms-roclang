import ../Cli/Clipboard as Clipboard
import ../Cli/Files as Files
import ../Lib/Digest as Digest

## `ms checksum`
ChecksumCmd :: [].{
	summary : Str
	summary = "Generate file checksum (MD5/SHA256)"

	usage : Str
	usage = "ms checksum <FILE> [md5|sha256]"

	run! : List(Str) => Try({}, _)
	run! = |args| match args {
		[file] => checksum!(file, "sha256")
		[file, algorithm] => checksum!(file, algorithm)
		_ => Err(Usage(usage))
	}

	## The line to print, such as `SHA256: 2cf2...`.
	label : Str, List(U8) -> Try(Str, [InvalidInput(Str)])
	label = |algorithm, bytes| {
		digest = Digest.hex(algorithm, bytes) ? |_| InvalidInput("Unsupported algorithm. Use 'md5' or 'sha256'")
		Ok("${algorithm.with_ascii_uppercased()}: ${digest}")
	}
}

checksum! : Str, Str => Try({}, _)
checksum! = |file, algorithm| {
	bytes = Files.read_bytes!(file)?
	line = ChecksumCmd.label(algorithm, bytes)?
	Clipboard.copy_and_print!(line)
}

expect ChecksumCmd.label("md5", "hello".to_utf8()) == Ok("MD5: 5d41402abc4b2a76b9719d911017c592")
expect ChecksumCmd.label("sha256", "hello".to_utf8()) == Ok("SHA256: 2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824")
expect ChecksumCmd.label("crc32", []) == Err(InvalidInput("Unsupported algorithm. Use 'md5' or 'sha256'"))
