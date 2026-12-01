import pf.Stdout
import ../Cli/Files as Files
import ../Cli/Style as Style
import ../Lib/LineDiff as LineDiff
import ../Lib/Text as Text

## `ms diff`
DiffCmd :: [].{
	summary : Str
	summary = "Show colored diff between two files"

	usage : Str
	usage = "ms diff <FILE1> <FILE2>"

	run! : List(Str) => Try({}, _)
	run! = |args| match args {
		[old_file, new_file] => {
			old = Files.read_utf8!(old_file)?
			new = Files.read_utf8!(new_file)?
			header = [Style.red("--- ${old_file}"), Style.green("+++ ${new_file}")]

			Stdout.line!(Str.join_with(header.concat(render(old, new)), "\n"))
		}
		_ => Err(Usage(usage))
	}

	## The diff body: one line per change, each hunk with three lines of
	## context, and `...` between hunks. Identical texts give no lines.
	render : Str, Str -> List(Str)
	render = |old, new| {
		edits = LineDiff.changes(Text.lines(old), Text.lines(new))
		hunks = LineDiff.hunks(edits, 3).map(|hunk| hunk.map(render_change))

		hunks.intersperse([Style.dim("...")]).join()
	}
}

render_change : LineDiff.Change -> Str
render_change = |change| match change {
	Delete(line) => Style.red("-${line}")
	Insert(line) => Style.green("+${line}")
	Equal(line) => " ${line}"
}

expect DiffCmd.render("a\nb\n", "a\nb\n") == []
expect DiffCmd.render("a\nb\nc", "a\nx\nc") == [" a", Style.red("-b"), Style.green("+x"), " c"]
expect DiffCmd.render("", "new") == [Style.green("+new")]
