import pf.Path
import pf.Stdout
import ../Cli/Files as Files
import ../Cli/Style as Style
import ../Lib/Text as Text

## `ms tree`
TreeCmd :: [].{
	summary : Str
	summary = "Display directory tree (gitignore-aware)"

	usage : Str
	usage = "ms tree [PATH] [-f|--files] [-L|--depth N]"

	run! : List(Str) => Try({}, _)
	run! = |args| {
		options = parse_options(args)?
		root = Path.utf8(options.path)
		is_directory = root.is_dir!() ?? False

		if !is_directory {
			return Err(InvalidInput("'${options.path}' is not a directory"))
		}

		listing = walk!(root, "", [".git"], 0, options)?
		directories = "${listing.directories.to_str()} directories"
		footer = if options.show_files { "${directories}, ${listing.files.to_str()} files" } else { directories }
		lines = listing.lines.prepend(Style.bold(Style.blue(options.path))).concat(["", footer])

		Stdout.line!(Str.join_with(lines, "\n"))
	}

	parse_options : List(Str) -> Try(Options, [InvalidInput(Str)])
	parse_options = |args| read_options(args, { path: ".", show_files: False, depth: Default })

	## The patterns of a .gitignore file. Negations (`!keep`) are not
	## supported and are skipped, as are comments.
	parse_gitignore : Str -> List(Str)
	parse_gitignore = |content|
		Text.lines(content)
			.map(|line| line.trim())
			.drop_if(|line| line.is_empty() or line.starts_with("#") or line.starts_with("!"))
			.map(|line| line.drop_suffix("/"))

	## Only two kinds of pattern are understood: an exact name, and `*suffix`.
	is_ignored : Str, List(Str) -> Bool
	is_ignored = |name, patterns|
		patterns.any(|pattern| if pattern.starts_with("*") { name.ends_with(pattern.drop_prefix("*")) } else { name == pattern })
}

# Options

Options : { path : Str, show_files : Bool, depth : [Default, Levels(U64)] }

read_options : List(Str), Options -> Try(Options, [InvalidInput(Str)])
read_options = |args, options| match args {
	[] => Ok(options)
	[flag, .. as rest] if flag == "-f" or flag == "--files" => read_options(rest, { ..options, show_files: True })
	[flag, levels_text, .. as rest] if flag == "-L" or flag == "--depth" => {
		levels = U64.from_str(levels_text) ? |_| InvalidInput("Depth must be a number, not '${levels_text}'")
		read_options(rest, { ..options, depth: Levels(levels) })
	}
	[flag] if flag == "-L" or flag == "--depth" => Err(InvalidInput("Missing a number after ${flag}"))
	[path, .. as rest] => read_options(rest, { ..options, path })
}

## Listing files makes trees long, so that mode stops at two levels unless told otherwise.
max_depth : Options -> U64
max_depth = |options| match options.depth {
	Levels(levels) => levels
	Default => if options.show_files { 2 } else { U64.highest }
}

# Walking

## The drawn lines of a subtree, and how many directories and files it shows.
Listing : { lines : List(Str), directories : U64, files : U64 }

Entry : { name : Str, path : Path, is_dir : Bool }

## List `directory` and everything below it. `prefix` is what the parents
## already drew to the left of each line. Ignore patterns add up on the way
## down: a .gitignore applies to its own directory and everything inside it.
walk! : Path, Str, List(Str), U64, Options => Try(Listing, [IoError(Str)])
walk! = |directory, prefix, inherited_patterns, depth, options| {
	if depth >= max_depth(options) {
		return Ok({ lines: [], directories: 0, files: 0 })
	}

	patterns = merge_patterns(inherited_patterns, read_gitignore!(directory))
	entries = list_entries!(directory, patterns, options.show_files)?
	var $listing = { lines: [], directories: 0, files: 0 }
	var $position = 0

	for entry in entries {
		$position = $position + 1
		is_last = $position == entries.len()
		connector = if is_last { "└── " } else { "├── " }

		if entry.is_dir {
			below_prefix = if is_last { "${prefix}    " } else { "${prefix}│   " }
			below = walk!(entry.path, below_prefix, patterns, depth + 1, options)?
			line = "${prefix}${connector}${Style.bold(Style.blue(entry.name))}"

			$listing = {
				lines: $listing.lines.append(line).concat(below.lines),
				directories: $listing.directories + 1 + below.directories,
				files: $listing.files + below.files,
			}
		} else {
			$listing = {
				lines: $listing.lines.append("${prefix}${connector}${entry.name}"),
				directories: $listing.directories,
				files: $listing.files + 1,
			}
		}
	}

	Ok($listing)
}

## The entries of a directory that should be shown, directories first, then by name.
list_entries! : Path, List(Str), Bool => Try(List(Entry), [IoError(Str)])
list_entries! = |directory, patterns, show_files| {
	paths = directory.list!().map_err(Files.io_error)?
	var $entries = []

	for path in paths {
		name = file_name(path)
		is_dir = path.is_dir!() ?? False

		if !TreeCmd.is_ignored(name, patterns) and (is_dir or show_files) {
			$entries = $entries.append({ name, path, is_dir })
		}
	}

	Ok($entries.sort_with(directories_first))
}

file_name : Path -> Str
file_name = |path| match path.filename() {
	Ok(name) => name.display()
	Err(_) => path.display()
}

directories_first : Entry, Entry -> [Before, Same, After]
directories_first = |left, right| {
	if left.is_dir == right.is_dir {
		Text.compare(left.name, right.name)
	} else if left.is_dir {
		Before
	} else {
		After
	}
}

read_gitignore! : Path => List(Str)
read_gitignore! = |directory| match directory.join(".gitignore").read_utf8!() {
	Ok(content) => TreeCmd.parse_gitignore(content)
	Err(_) => []
}

## Add the patterns that are not known yet.
merge_patterns : List(Str), List(Str) -> List(Str)
merge_patterns = |known, added|
	added.fold(known, |patterns, pattern| if patterns.contains(pattern) { patterns } else { patterns.append(pattern) })

expect TreeCmd.parse_options([]) == Ok({ path: ".", show_files: False, depth: Default })
expect TreeCmd.parse_options(["src", "-f"]) == Ok({ path: "src", show_files: True, depth: Default })
expect TreeCmd.parse_options(["--depth", "3", "src"]) == Ok({ path: "src", show_files: False, depth: Levels(3) })
expect TreeCmd.parse_options(["-L", "deep"]) == Err(InvalidInput("Depth must be a number, not 'deep'"))
expect TreeCmd.parse_options(["-L"]) == Err(InvalidInput("Missing a number after -L"))
expect max_depth({ path: ".", show_files: True, depth: Default }) == 2
expect max_depth({ path: ".", show_files: True, depth: Levels(5) }) == 5
expect TreeCmd.parse_gitignore("# build\ntarget/\n\n*.log\n!keep.log\n  node_modules  ") == ["target", "*.log", "node_modules"]
expect TreeCmd.is_ignored("target", ["target", "*.log"])
expect TreeCmd.is_ignored("debug.log", ["target", "*.log"])
expect !TreeCmd.is_ignored("targets", ["target", "*.log"])
expect merge_patterns([".git", "target"], ["target", "dist"]) == [".git", "target", "dist"]
