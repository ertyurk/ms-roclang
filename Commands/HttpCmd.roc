import http.Request
import pf.Http
import pf.Stdout
import ../Cli/Style as Style
import ../Lib/JsonValue as JsonValue

## `ms http`
HttpCmd :: [].{
	summary : Str
	summary = "Make HTTP requests"

	usage : Str
	usage = "ms http <GET|POST|PUT|DELETE|PATCH|HEAD> <URL> [BODY]"

	run! : List(Str) => Try({}, _)
	run! = |args| match args {
		[method, url] => send!(method, url, NoBody)
		[method, url, body] => send!(method, url, Body(body))
		_ => Err(Usage(usage))
	}

	## Build the request. A body is only sent with POST, PUT and PATCH, and is
	## always labelled as JSON.
	build_request : Str, Str, [NoBody, Body(Str)] -> Try(Request, [InvalidInput(Str)])
	build_request = |method, url, body| {
		without_body = |verb| Request.from_method(verb).with_uri(url)
		with_body = |verb| match body {
			Body(text) => without_body(verb).add_header("Content-Type", "application/json").with_body(text.to_utf8())
			NoBody => without_body(verb)
		}

		match method.with_ascii_uppercased() {
			"GET" => Ok(without_body(GET))
			"POST" => Ok(with_body(POST))
			"PUT" => Ok(with_body(PUT))
			"DELETE" => Ok(without_body(DELETE))
			"PATCH" => Ok(with_body(PATCH))
			"HEAD" => Ok(without_body(HEAD))
			_ => Err(InvalidInput("Unsupported method: ${method}"))
		}
	}

	## The response as shown on screen: status line, headers, then the body,
	## which is pretty-printed when it is JSON.
	render : U16, List((Str, Str)), Str -> Str
	render = |status, headers, body| {
		header_lines = headers.map(|(name, value)| "  ${Style.cyan(name)}: ${value}")
		body_lines = if body.is_empty() {
			[]
		} else {
			readable = match JsonValue.parse(body) {
				Ok(document) => document.to_pretty()
				Err(_) => body
			}
			["", Style.dim("--- Body ---"), readable]
		}

		Str.join_with([status_line(status), Style.dim("--- Headers ---")].concat(header_lines).concat(body_lines), "\n")
	}
}

send! : Str, Str, [NoBody, Body(Str)] => Try({}, _)
send! = |method, url, body| {
	request = HttpCmd.build_request(method, url, body)?
	response = Http.send!(request, {}) ? |problem| HttpError(Str.inspect(problem))
	headers = response.headers().map(|header| (header.name, header.value))

	Stdout.line!(HttpCmd.render(response.status(), headers, Str.from_utf8_lossy(response.body())))
}

## Green for success, yellow for client errors, red for everything else.
status_line : U16 -> Str
status_line = |status| {
	text = "${status.to_str()} ${reason_phrase(status)}".trim_end()

	if status >= 200 and status < 300 {
		Style.bold(Style.green(text))
	} else if status >= 400 and status < 500 {
		Style.bold(Style.yellow(text))
	} else {
		Style.bold(Style.red(text))
	}
}

## The standard phrase for the common status codes.
reason_phrase : U16 -> Str
reason_phrase = |status| match status {
	200 => "OK"
	201 => "Created"
	202 => "Accepted"
	204 => "No Content"
	301 => "Moved Permanently"
	302 => "Found"
	304 => "Not Modified"
	307 => "Temporary Redirect"
	308 => "Permanent Redirect"
	400 => "Bad Request"
	401 => "Unauthorized"
	403 => "Forbidden"
	404 => "Not Found"
	405 => "Method Not Allowed"
	409 => "Conflict"
	410 => "Gone"
	422 => "Unprocessable Entity"
	429 => "Too Many Requests"
	500 => "Internal Server Error"
	501 => "Not Implemented"
	502 => "Bad Gateway"
	503 => "Service Unavailable"
	504 => "Gateway Timeout"
	_ => ""
}

expect HttpCmd.build_request("get", "http://localhost", NoBody).map_ok(|request| request.method_str()) == Ok("GET")
expect HttpCmd.build_request("POST", "http://localhost", Body("{}")).map_ok(|request| request.body()) == Ok("{}".to_utf8())
expect HttpCmd.build_request("GET", "http://localhost", Body("{}")).map_ok(|request| request.body()) == Ok([])
expect HttpCmd.build_request("FETCH", "http://localhost", NoBody).map_ok(|request| request.uri()) == Err(InvalidInput("Unsupported method: FETCH"))

expect
	HttpCmd.render(200, [("content-type", "application/json")], "{\"ok\":true}")
		== "${Style.bold(Style.green("200 OK"))}\n${Style.dim("--- Headers ---")}\n  ${Style.cyan("content-type")}: application/json\n\n${Style.dim("--- Body ---")}\n{\n  \"ok\": true\n}"

expect HttpCmd.render(404, [], "") == "${Style.bold(Style.yellow("404 Not Found"))}\n${Style.dim("--- Headers ---")}"
expect HttpCmd.render(599, [], "oops") == "${Style.bold(Style.red("599"))}\n${Style.dim("--- Headers ---")}\n\n${Style.dim("--- Body ---")}\noops"
