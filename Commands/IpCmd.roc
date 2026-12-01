import pf.Cmd
import pf.Http
import pf.OsStr
import pf.Stderr
import pf.Stdout
import pf.System
import ../Lib/Text as Text

## `ms ip`
##
## The platform has no way to list network interfaces, so the local address
## comes from the operating system's own tools. The public address is whatever
## api.ipify.org sees the request coming from.
IpCmd :: [].{
	summary : Str
	summary = "Show local or public IP address"

	usage : Str
	usage = "ms ip [local|public|both]"

	run! : List(Str) => Try({}, _)
	run! = |args| match args {
		["local"] => {
			address = local_ip!()?
			Stdout.line!("Local: ${address}")
		}
		["public"] => {
			address = public_ip!()?
			Stdout.line!("Public: ${address}")
		}
		[] | [_] => {
			# Show what can be found: a missing address is not a failure here.
			match local_ip!() {
				Ok(address) => Stdout.line!("Local:  ${address}")?
				Err(_) => {}
			}

			match public_ip!() {
				Ok(address) => Stdout.line!("Public: ${address}")
				Err(HttpError(reason)) => Stderr.line!("Public: unavailable (${reason})")
			}
		}
		_ => Err(Usage(usage))
	}
}

local_ip! : () => Try(Str, [IoError(Str)])
local_ip! = || {
	# Each command is a program followed by its arguments.
	commands = match System.target!().os() {
		MacOS(_) => [["ipconfig", "getifaddr", "en0"], ["ipconfig", "getifaddr", "en1"]]
		Linux(_) => [["hostname", "-I"]]
		Windows(_) => []
	}

	first_address!(commands)
}

## The first address printed by the first command that prints one.
first_address! : List(List(Str)) => Try(Str, [IoError(Str)])
first_address! = |commands| match commands {
	[[program, .. as arguments], .. as rest] => {
		printed = match Cmd.new(OsStr.from_str(program)).args(arguments.map(OsStr.from_str)).run!() {
			Ok(output) => output.stdout_utf8_lossy()
			Err(_) => ""
		}

		match Text.words(printed) {
			[address, ..] => Ok(address)
			[] => first_address!(rest)
		}
	}
	_ => Err(IoError("Could not determine local IP"))
}

public_ip! : () => Try(Str, [HttpError(Str)])
public_ip! = || {
	body = Http.get_utf8!("https://api.ipify.org", {}) ? |_| HttpError("Cannot connect to ipify")
	address = body.trim()

	if address.is_empty() {
		Err(HttpError("Could not determine public IP"))
	} else {
		Ok(address)
	}
}
