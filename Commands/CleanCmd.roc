import pf.Env
import pf.Path
import pf.Stdout
import ../Cli/Files as Files

## `ms clean`
CleanCmd :: [].{
	summary : Str
	summary = "Clean temporary files"

	usage : Str
	usage = "ms clean swaps"

	run! : List(Str) => Try({}, _)
	run! = |args| match args {
		["swaps"] => clean_swaps!()
		_ => Err(Usage(usage))
	}
}

## Delete the swap files Neovim leaves behind after a crash.
clean_swaps! : () => Try({}, _)
clean_swaps! = || {
	home = Env.var_str!("HOME") ? |_| InvalidInput("Could not determine home directory")
	swap_dir = Path.utf8("${home}/.local/state/nvim/swap")
	is_present = swap_dir.exists!() ?? False

	if !is_present {
		return Stdout.line!("No swap directory found at ${swap_dir.display()}")
	}

	entries = swap_dir.list!().map_err(Files.io_error)?
	swap_files = entries.keep_if(|entry| entry.display().ends_with(".swp"))

	for swap_file in swap_files {
		swap_file.delete!().map_err(Files.io_error)?
	}

	if swap_files.is_empty() {
		Stdout.line!("No swap files found")
	} else {
		Stdout.line!("Removed ${swap_files.len().to_str()} swap file(s)")
	}
}
