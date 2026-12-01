import pf.Stdout
import ../Cli/Files as Files
import ../Cli/Style as Style
import ../Lib/Text as Text
import ../Lib/Utf8 as Utf8

## `ms env`
EnvCmd :: [].{
	summary : Str
	summary = "Display .env file with sensitive values masked"

	usage : Str
	usage = "ms env <FILE>"

	run! : List(Str) => Try({}, _)
	run! = |args| match args {
		[file] => {
			content = Files.read_utf8!(file)?
			Stdout.line!(Str.join_with(Text.lines(content).map(render_line), "\n"))
		}
		_ => Err(Usage(usage))
	}

	## Color one line of a .env file, hiding the value when the key looks secret.
	render_line : Str -> Str
	render_line = |line| {
		entry = line.trim()

		if entry.is_empty() or entry.starts_with("#") {
			Style.dim(line)
		} else {
			match entry.split_first("=") {
				Ok({ before: key, after: value }) =>
					if is_sensitive(key) {
						"${Style.yellow(key)}=${Style.red(mask(value))}"
					} else {
						"${Style.cyan(key)}=${Style.white(value)}"
					}
				Err(NotFound) => line
			}
		}
	}

	## Whether a key names something that should not be shown on screen.
	is_sensitive : Str -> Bool
	is_sensitive = |key| {
		name = key.with_ascii_uppercased()
		["SECRET", "PASSWORD", "PASSWD", "TOKEN", "KEY", "API", "AUTH", "CREDENTIAL", "PRIVATE"].any(|marker| name.contains(marker))
	}

	## Keep the first two characters and star out the rest. Short values are
	## starred out completely, so their length is all that leaks.
	mask : Str -> Str
	mask = |value| {
		characters = Utf8.chars(unquote(value))
		count = characters.len()

		if count <= 4 {
			"*".repeat(count)
		} else {
			Str.join_with(characters.take_first(2), "").concat("*".repeat(count - 2))
		}
	}
}

unquote : Str -> Str
unquote = |value| value.drop_prefix("\"").drop_suffix("\"").drop_prefix("'").drop_suffix("'")

expect EnvCmd.is_sensitive("API_KEY")
expect EnvCmd.is_sensitive("db_password")
expect EnvCmd.is_sensitive("GITHUB_TOKEN")
expect !EnvCmd.is_sensitive("PORT")
expect !EnvCmd.is_sensitive("DATABASE_HOST")
expect EnvCmd.mask("supersecret") == "su*********"
expect EnvCmd.mask("\"quoted-value\"") == "qu**********"
expect EnvCmd.mask("abcd") == "****"
expect EnvCmd.mask("") == ""
expect EnvCmd.render_line("PORT=8080") == "${Style.cyan("PORT")}=${Style.white("8080")}"
expect EnvCmd.render_line("API_KEY=sk-12345") == "${Style.yellow("API_KEY")}=${Style.red("sk******")}"
expect EnvCmd.render_line("# comment") == Style.dim("# comment")
expect EnvCmd.render_line("export") == "export"
