import pf.Cmd
import pf.OsStr
import pf.Stderr
import pf.Stdin
import pf.Stdout

## `ms db`
##
## The original links a PostgreSQL driver. Roc has no such package yet, so
## this version drives the `psql` client instead: one `psql` process per query.
DbCmd :: [].{
	summary : Str
	summary = "Connect to a PostgreSQL database"

	usage : Str
	usage = "ms db <postgres://user:password@host:port/database>"

	run! : List(Str) => Try({}, _)
	run! = |args| match args {
		[connection] => {
			validate(connection)?
			if !Cmd.check_available!("psql") {
				return Err(DatabaseError("the psql client is not installed or not on PATH"))
			}

			Stdout.line!("Connecting to PostgreSQL database...")?
			_ = query!(connection, "SELECT 1")?
			Stdout.line!("Connected successfully!")?
			Stdout.line!("Interactive SQL session started. Type 'exit' or 'quit' to end.\n")?
			session!(connection)
		}
		_ => Err(Usage(usage))
	}

	## Only `postgres://` and `postgresql://` URLs are accepted.
	validate : Str -> Try({}, [DatabaseError(Str)])
	validate = |connection| match connection {
		"postgres://${_}" | "postgresql://${_}" => Ok({})
		"${_}://${_}" => Err(DatabaseError("Only PostgreSQL connections are supported"))
		_ => Err(DatabaseError("Invalid connection string: expected a postgres:// URL"))
	}
}

## Prompt for queries until `exit`, `quit` or the end of input.
session! : Str => Try({}, _)
session! = |connection| {
	Stdout.write!("sql> ")?

	match Stdin.line!() {
		Err(EndOfInput) => Stdout.line!("")
		Err(_) => Err(IoError("could not read standard input"))
		Ok(input) => {
			statement = input.trim()

			if statement.is_empty() {
				session!(connection)
			} else if statement.caseless_ascii_equals("exit") or statement.caseless_ascii_equals("quit") {
				Stdout.line!("Goodbye!")
			} else {
				# A failing query is reported, and the session carries on.
				match query!(connection, statement) {
					Ok("") => Stdout.line!("Query executed successfully. No results returned.")?
					Ok(csv) => Stdout.line!(csv)?
					Err(DatabaseError(reason)) => Stderr.line!("Query error: ${reason}")?
				}
				session!(connection)
			}
		}
	}
}

## Run one statement and return its result rows as CSV.
query! : Str, Str => Try(Str, [DatabaseError(Str)])
query! = |connection, statement| {
	command = Cmd.new("psql").args([OsStr.from_str(connection), "--csv", "--quiet", "--command", OsStr.from_str(statement)])
	output = command.run!() ? |_| DatabaseError("could not run psql")

	match output.status {
		Exited(0) => Ok(output.stdout_utf8_lossy().trim())
		_ => Err(DatabaseError(output.stderr_utf8_lossy().trim()))
	}
}

expect DbCmd.validate("postgres://user:secret@localhost:5432/app") == Ok({})
expect DbCmd.validate("postgresql://localhost/app") == Ok({})
expect DbCmd.validate("mysql://localhost/app") == Err(DatabaseError("Only PostgreSQL connections are supported"))
expect DbCmd.validate("localhost") == Err(DatabaseError("Invalid connection string: expected a postgres:// URL"))
