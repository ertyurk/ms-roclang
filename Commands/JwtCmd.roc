import pf.Stdout
import pf.Utc
import ../Lib/Base64 as Base64
import ../Lib/Calendar as Calendar
import ../Lib/JsonValue as JsonValue

## `ms jwt`
##
## Decodes a token for reading. The signature is shown, never verified.
JwtCmd :: [].{
	summary : Str
	summary = "Decode and inspect a JWT token"

	usage : Str
	usage = "ms jwt <TOKEN>"

	run! : List(Str) => Try({}, _)
	run! = |args| match args {
		[token] => {
			now = (Utc.now!().to_millis_since_epoch() // 1000).to_i64_wrap()
			report = describe(token, now)?
			Stdout.line!(report)
		}
		_ => Err(Usage(usage))
	}

	## The decoded header and payload, the time claims as dates, and the raw
	## signature. `now` is the current time in seconds since the epoch.
	describe : Str, I64 -> Try(Str, [InvalidInput(Str), InvalidJson(Str)])
	describe = |token, now| match token.trim().split_on(".") {
		[header_part, payload_part, signature] => {
			header = decode_part(header_part)?
			payload = decode_part(payload_part)?
			sections = [
				["--- Header ---", header.to_pretty()],
				["", "--- Payload ---", payload.to_pretty()],
				expiration_lines(payload, now),
				issued_lines(payload),
				["", "--- Signature ---", signature],
			]

			Ok(Str.join_with(sections.join(), "\n"))
		}
		_ => Err(InvalidInput("Invalid JWT: expected 3 parts separated by '.'"))
	}
}

## A header or payload: URL-safe Base64 around UTF-8 around JSON.
decode_part : Str -> Try(JsonValue, [InvalidInput(Str), InvalidJson(Str)])
decode_part = |part| {
	bytes = Base64.decode_url(part) ? |_| InvalidInput("Invalid base64 in JWT")
	json = Str.from_utf8(bytes) ? |_| InvalidInput("Invalid UTF-8 in JWT")

	JsonValue.parse(json)
}

expiration_lines : JsonValue, I64 -> List(Str)
expiration_lines = |payload, now| match time_claim(payload, "exp") {
	Ok(expires_at) => {
		status = if expires_at < now { "EXPIRED" } else { "valid" }
		["", "--- Expiration ---", "${Calendar.format_utc(expires_at)} (${status})"]
	}
	Err(Absent) => []
}

issued_lines : JsonValue -> List(Str)
issued_lines = |payload| match time_claim(payload, "iat") {
	Ok(issued_at) => ["Issued at: ${Calendar.format_utc(issued_at)}"]
	Err(Absent) => []
}

## A claim holding seconds since the epoch, such as `exp` or `iat`.
time_claim : JsonValue, Str -> Try(I64, [Absent])
time_claim = |payload, name| {
	claim = payload.get(name) ? |_| Absent
	claim.to_i64().map_err(|_| Absent)
}

# The example token from jwt.io.
expect
	JwtCmd.describe("eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjM0NTY3ODkwIiwibmFtZSI6IkpvaG4gRG9lIiwiaWF0IjoxNTE2MjM5MDIyfQ.SflKxwRJSMeKKF2QT4fwpMeJf36POk6yJV_adQssw5c", 0)
		== Ok("--- Header ---\n{\n  \"alg\": \"HS256\",\n  \"typ\": \"JWT\"\n}\n\n--- Payload ---\n{\n  \"sub\": \"1234567890\",\n  \"name\": \"John Doe\",\n  \"iat\": 1516239022\n}\nIssued at: 2018-01-18 01:30:22 UTC\n\n--- Signature ---\nSflKxwRJSMeKKF2QT4fwpMeJf36POk6yJV_adQssw5c")

expect JwtCmd.describe("eyJhbGciOiJub25lIn0.eyJleHAiOjE1MTYyNDI2MjJ9.sig", 1_516_242_623) == Ok("--- Header ---\n{\n  \"alg\": \"none\"\n}\n\n--- Payload ---\n{\n  \"exp\": 1516242622\n}\n\n--- Expiration ---\n2018-01-18 02:30:22 UTC (EXPIRED)\n\n--- Signature ---\nsig")
expect JwtCmd.describe("eyJhbGciOiJub25lIn0.eyJleHAiOjE1MTYyNDI2MjJ9.sig", 1_516_242_622).map_ok(|report| report.contains("2018-01-18 02:30:22 UTC (valid)")) == Ok(True)
expect JwtCmd.describe("only.two", 0) == Err(InvalidInput("Invalid JWT: expected 3 parts separated by '.'"))
expect JwtCmd.describe("!!!.e30.sig", 0) == Err(InvalidInput("Invalid base64 in JWT"))
