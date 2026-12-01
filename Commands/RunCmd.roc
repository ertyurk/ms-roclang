import pf.Cmd
import pf.Monotonic
import pf.OsStr
import pf.Stdout
import ../Cli/Style as Style

## `ms run`
RunCmd :: [].{
	summary : Str
	summary = "Run file based on extension"

	usage : Str
	usage = "ms run <FILE> [-- ARGS...]"

	run! : List(Str) => Try({}, _)
	run! = |args| match args {
		[file, "--", .. as extra] => execute!(file, extra)
		[file, .. as extra] => execute!(file, extra)
		[] => Err(Usage(usage))
	}

	## Pick the tool that runs a file, going by its extension.
	runner_for : Str -> Try(Runner, [InvalidInput(Str)])
	runner_for = |file| match extension(file) {
		"go" => Ok({ program: "go", arguments: ["run"], banner: Style.bold(Style.blue("Golang triggered")) })
		"py" => Ok({ program: "uv", arguments: ["run"], banner: Style.bold(Style.green("uv for python triggered")) })
		"js" => Ok({ program: "node", arguments: [], banner: Style.bold(Style.yellow("Node interpreter triggered")) })
		"ts" => Ok({ program: "deno", arguments: ["run", "--allow-all"], banner: Style.bold(Style.blue("TypeScript triggered. Running with Deno.")) })
		"mojo" | "🔥" => Ok({ program: "mojo", arguments: [], banner: Style.bold(Style.red("Mojo triggered 🔥")) })
		other => Err(InvalidInput("Unknown file type: ${other}"))
	}
}

## `arguments` go between the program and the file, as in `deno run --allow-all <file>`.
Runner : { program : Str, arguments : List(Str), banner : Str }

## The text after the last dot of the file name, or nothing if it has no dot.
extension : Str -> Str
extension = |file| {
	name = match file.split_last("/") {
		Ok({ after, .. }) => after
		Err(NotFound) => file
	}

	match name.split_last(".") {
		Ok({ after, .. }) => after
		Err(NotFound) => ""
	}
}

## Run the file with the terminal attached, then report how long it took.
execute! : Str, List(Str) => Try({}, _)
execute! = |file, extra| {
	runner = RunCmd.runner_for(file)?
	arguments = runner.arguments.append(file).concat(extra).map(OsStr.from_str)

	Stdout.line!(runner.banner)?

	started = Monotonic.now!()
	output = Cmd.new(OsStr.from_str(runner.program)).args(arguments).inherit_stdio().run!() ? |problem| match problem {
		CmdErr(reason) => Failed("Failed to execute command: ${reason.to_str()}")
		Interrupted => Interrupted
	}
	elapsed = started.elapsed!()

	Stdout.line!("Task duration: ${elapsed.to_millis().to_str()}ms")?

	match output.status {
		Exited(0) => Ok({})
		Exited(code) => Err(Failed("Command exited with code ${code.to_str()}"))
		Signaled(signal) => Err(Failed("Command was stopped by signal ${signal.to_str()}"))
	}
}

expect RunCmd.runner_for("main.go").map_ok(|runner| runner.program) == Ok("go")
expect RunCmd.runner_for("scripts/job.py").map_ok(|runner| runner.arguments) == Ok(["run"])
expect RunCmd.runner_for("server.ts").map_ok(|runner| runner.arguments) == Ok(["run", "--allow-all"])
expect RunCmd.runner_for("model.🔥").map_ok(|runner| runner.program) == Ok("mojo")
expect RunCmd.runner_for("notes.txt").map_ok(|runner| runner.program) == Err(InvalidInput("Unknown file type: txt"))
expect RunCmd.runner_for("v1.2/Makefile").map_ok(|runner| runner.program) == Err(InvalidInput("Unknown file type: "))
