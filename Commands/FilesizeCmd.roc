import pf.Path
import ../Cli/Clipboard as Clipboard
import ../Cli/Files as Files

## `ms filesize`
FilesizeCmd :: [].{
	summary : Str
	summary = "Get human-readable file size or convert bytes"

	usage : Str
	usage = "ms filesize <FILE|BYTES>"

	run! : List(Str) => Try({}, _)
	run! = |args| match args {
		[input] => {
			path = Path.utf8(input)
			is_path = path.exists!() ?? False
			result = if is_path {
				size = path.size_in_bytes!().map_err(Files.io_error)?
				"${format_bytes(size)} (${input})"
			} else {
				bytes = U64.from_str(input) ? |_| InvalidInput("Input must be a valid file path or number of bytes")
				format_bytes(bytes)
			}

			Clipboard.copy_and_print!(result)
		}
		_ => Err(Usage(usage))
	}

	## A byte count in the largest unit that keeps it at 1 or above, with one
	## decimal. Units are binary: 1 KB is 1024 B.
	format_bytes : U64 -> Str
	format_bytes = |bytes| {
		if bytes < 1024 {
			return "${bytes.to_str()} B"
		}

		units = ["KB", "MB", "GB", "TB", "PB"]
		var $unit_index = 0
		var $unit_size = 1024

		while bytes // $unit_size >= 1024 and $unit_index + 1 < units.len() {
			$unit_index = $unit_index + 1
			$unit_size = $unit_size * 1024
		}

		# Round to tenths with integer math. Rounding up can carry into the whole part.
		tenths = ((bytes % $unit_size) * 10 + $unit_size // 2) // $unit_size
		whole = bytes // $unit_size + tenths // 10
		unit = units.get($unit_index) ?? "PB"

		"${whole.to_str()}.${(tenths % 10).to_str()} ${unit}"
	}
}

expect FilesizeCmd.format_bytes(0) == "0 B"
expect FilesizeCmd.format_bytes(512) == "512 B"
expect FilesizeCmd.format_bytes(1023) == "1023 B"
expect FilesizeCmd.format_bytes(1024) == "1.0 KB"
expect FilesizeCmd.format_bytes(1536) == "1.5 KB"
expect FilesizeCmd.format_bytes(1_048_575) == "1024.0 KB"
expect FilesizeCmd.format_bytes(1_048_576) == "1.0 MB"
expect FilesizeCmd.format_bytes(1_073_741_824) == "1.0 GB"
expect FilesizeCmd.format_bytes(1_099_511_627_776) == "1.0 TB"
expect FilesizeCmd.format_bytes(1_125_899_906_842_624) == "1.0 PB"
expect FilesizeCmd.format_bytes(1_152_921_504_606_846_976) == "1024.0 PB"
