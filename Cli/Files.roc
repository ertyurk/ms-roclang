import pf.IOErr
import pf.Path

## File reading with errors already phrased for the user.
Files :: [].{
	read_utf8! : Str => Try(Str, [IoError(Str)])
	read_utf8! = |path| Path.utf8(path).read_utf8!().map_err(io_error)

	read_bytes! : Str => Try(List(U8), [IoError(Str)])
	read_bytes! = |path| Path.utf8(path).read_bytes!().map_err(io_error)

	## Turn a platform path error into this program's `IoError`, keeping the path in the message.
	io_error : [PathErr(IOErr, Path)] -> [IoError(Str)]
	io_error = |err| match err {
		PathErr(reason, path) => IoError("${path.display()}: ${reason.to_str()}")
	}
}
