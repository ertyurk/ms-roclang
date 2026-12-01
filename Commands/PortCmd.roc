import pf.Duration
import pf.Stdout
import pf.Tcp

## `ms port`
PortCmd :: [].{
	summary : Str
	summary = "Check if a port is open or listen on it"

	usage : Str
	usage = "ms port <check|listen> <PORT>"

	run! : List(Str) => Try({}, _)
	run! = |args| match args {
		["check", port_text] => {
			port = parse_port(port_text)?
			check!(port)
		}
		["listen", port_text] => {
			port = parse_port(port_text)?
			listen!(port)
		}
		_ => Err(Usage(usage))
	}

	parse_port : Str -> Try(U16, [InvalidInput(Str)])
	parse_port = |text| U16.from_str(text).map_err(|_| InvalidInput("Invalid port number"))
}

host : Str
host = "127.0.0.1"

## A port is open when something on this machine accepts a connection on it.
check! : U16 => Try({}, _)
check! = |port| {
	timeouts = { connect_timeout: Duration.seconds(2), io_timeout: Duration.seconds(2) }
	state = if Tcp.connect!(host, port, timeouts).is_ok() { "OPEN" } else { "CLOSED" }

	Stdout.line!("Port ${port.to_str()} is ${state}")
}

## Accept connections until interrupted, reporting each one. Handy for
## checking that a client can reach this machine.
listen! : U16 => Try({}, _)
listen! = |port| {
	listener = Tcp.listen!(host, port, Duration.seconds(5)) ? |problem| match problem {
		TcpErr(reason) => Failed("Cannot bind to port ${port.to_str()}: ${reason.to_str()}")
		Interrupted => Interrupted
	}
	var $connections = 0

	Stdout.line!("Listening on ${host}:${port.to_str()}...")?
	Stdout.line!("Press Ctrl+C to stop.")?

	while True {
		_connection = listener.accept!({ accept_timeout: NoTimeout, io_timeout: Duration.seconds(5) }) ? |problem| match problem {
			TcpErr(reason) => IoError("Cannot accept connection: ${reason.to_str()}")
			Closed => IoError("Cannot accept connection: the listener was closed")
			Interrupted => Interrupted
		}
		$connections = $connections + 1
		Stdout.line!("Connection ${$connections.to_str()} received")?
	}

	Ok({})
}

expect PortCmd.parse_port("8080") == Ok(8080)
expect PortCmd.parse_port("65535") == Ok(65535)
expect PortCmd.parse_port("65536") == Err(InvalidInput("Invalid port number"))
expect PortCmd.parse_port("http") == Err(InvalidInput("Invalid port number"))
