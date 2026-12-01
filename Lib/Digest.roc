import Hex
import Md5

## Hash bytes with an algorithm chosen by name, as the `hash` and `checksum` commands do.
Digest :: [].{
	## Lowercase hex digest. `algorithm` is `md5` or `sha256`, in any case.
	hex : Str, List(U8) -> Try(Str, [UnsupportedAlgorithm])
	hex = |algorithm, bytes| match algorithm.with_ascii_lowercased() {
		"md5" => Ok(Hex.encode(Md5.hash(bytes)))
		"sha256" => Ok(Crypto.SHA256.hash(bytes).to_hex())
		_ => Err(UnsupportedAlgorithm)
	}
}

expect Digest.hex("md5", "hello".to_utf8()) == Ok("5d41402abc4b2a76b9719d911017c592")
expect Digest.hex("SHA256", "hello".to_utf8()) == Ok("2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824")
expect Digest.hex("sha256", []) == Ok("e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
expect Digest.hex("sha1", []) == Err(UnsupportedAlgorithm)
