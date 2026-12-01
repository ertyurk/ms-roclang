import ../Cli/Clipboard as Clipboard
import ../Cli/Input as Input
import ../Lib/Ascii as Ascii

## `ms branch`
BranchCmd :: [].{
	summary : Str
	summary = "Convert text to Git branch-friendly format"

	usage : Str
	usage = "ms branch [TEXT]"

	run! : List(Str) => Try({}, _)
	run! = |args| {
		text = Input.required_text!(args, "No text provided")?
		Clipboard.copy_and_print!(to_branch_name(text))
	}

	## Lowercase the text and join its runs of letters and digits with single dashes.
	to_branch_name : Str -> Str
	to_branch_name = |text| {
		dashed = text.to_utf8().map(|byte| if is_name_byte(byte) { Ascii.to_lower(byte) } else { '-' })
		# Dropping the empty pieces collapses repeated dashes and trims both ends.
		words = dashed.split_on('-').drop_if(|word| word.is_empty()).map(|word| Str.from_utf8_lossy(word))

		Str.join_with(words, "-")
	}
}

## ASCII letters and digits, plus the bytes of any non-ASCII character.
is_name_byte : U8 -> Bool
is_name_byte = |byte| Ascii.is_alphanumeric(byte) or byte >= 0x80

expect BranchCmd.to_branch_name("Fix: urgent bug") == "fix-urgent-bug"
expect BranchCmd.to_branch_name("v1.2.3") == "v1-2-3"
expect BranchCmd.to_branch_name("  --Add  OAuth2 login!! ") == "add-oauth2-login"
expect BranchCmd.to_branch_name("feature/user_profile") == "feature-user-profile"
expect BranchCmd.to_branch_name("café menu") == "café-menu"
expect BranchCmd.to_branch_name("!!!") == ""
