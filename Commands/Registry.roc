import pf.Stderr
import pf.Stdout
import ../Lib/Text as Text
import Base64Cmd
import BranchCmd
import CaseCmd
import ChecksumCmd
import CleanCmd
import ColorCmd
import ConvertCmd
import CronCmd
import DateCmd
import DbCmd
import DiffCmd
import EnvCmd
import EpochCmd
import FilesizeCmd
import FlattenCmd
import HashCmd
import HttpCmd
import InspectCmd
import IpCmd
import JsonCmd
import JwtCmd
import PasswordCmd
import PortCmd
import QrCmd
import RegexCmd
import RunCmd
import TreeCmd
import UrlCmd
import UuidCmd

## The list of commands, and the top level of the command line: help,
## version, and handing the remaining arguments to the chosen command.
##
## Adding a command takes three lines here: an import, a row in `commands`
## and an arm in `dispatch!`.
Registry :: [].{
	run! : List(Str) => Try({}, _)
	run! = |args| match args {
		[] => {
			Stderr.line!(help)?
			Err(Exit(2))
		}
		[flag] if flag == "--help" or flag == "-h" or flag == "help" => Stdout.line!(help)
		[flag] if flag == "--version" or flag == "-V" => Stdout.line!("ms ${version}")
		[name, flag] if flag == "--help" or flag == "-h" => {
			text = command_help(name)?
			Stdout.line!(text)
		}
		[name, .. as rest] => dispatch!(name, rest)
	}
}

## Same version as the Rust original this is a port of.
version : Str
version = "0.2.0"

Command : { name : Str, summary : Str, usage : Str }

## Every command, in the order `ms --help` lists them.
commands : List(Command)
commands = [
	{ name: "base64", summary: Base64Cmd.summary, usage: Base64Cmd.usage },
	{ name: "branch", summary: BranchCmd.summary, usage: BranchCmd.usage },
	{ name: "case", summary: CaseCmd.summary, usage: CaseCmd.usage },
	{ name: "checksum", summary: ChecksumCmd.summary, usage: ChecksumCmd.usage },
	{ name: "clean", summary: CleanCmd.summary, usage: CleanCmd.usage },
	{ name: "color", summary: ColorCmd.summary, usage: ColorCmd.usage },
	{ name: "convert", summary: ConvertCmd.summary, usage: ConvertCmd.usage },
	{ name: "cron", summary: CronCmd.summary, usage: CronCmd.usage },
	{ name: "date", summary: DateCmd.summary, usage: DateCmd.usage },
	{ name: "db", summary: DbCmd.summary, usage: DbCmd.usage },
	{ name: "diff", summary: DiffCmd.summary, usage: DiffCmd.usage },
	{ name: "env", summary: EnvCmd.summary, usage: EnvCmd.usage },
	{ name: "epoch", summary: EpochCmd.summary, usage: EpochCmd.usage },
	{ name: "filesize", summary: FilesizeCmd.summary, usage: FilesizeCmd.usage },
	{ name: "flatten", summary: FlattenCmd.summary, usage: FlattenCmd.usage },
	{ name: "hash", summary: HashCmd.summary, usage: HashCmd.usage },
	{ name: "http", summary: HttpCmd.summary, usage: HttpCmd.usage },
	{ name: "inspect", summary: InspectCmd.summary, usage: InspectCmd.usage },
	{ name: "ip", summary: IpCmd.summary, usage: IpCmd.usage },
	{ name: "json", summary: JsonCmd.summary, usage: JsonCmd.usage },
	{ name: "jwt", summary: JwtCmd.summary, usage: JwtCmd.usage },
	{ name: "password", summary: PasswordCmd.summary, usage: PasswordCmd.usage },
	{ name: "port", summary: PortCmd.summary, usage: PortCmd.usage },
	{ name: "qr", summary: QrCmd.summary, usage: QrCmd.usage },
	{ name: "regex", summary: RegexCmd.summary, usage: RegexCmd.usage },
	{ name: "run", summary: RunCmd.summary, usage: RunCmd.usage },
	{ name: "tree", summary: TreeCmd.summary, usage: TreeCmd.usage },
	{ name: "url", summary: UrlCmd.summary, usage: UrlCmd.usage },
	{ name: "uuid", summary: UuidCmd.summary, usage: UuidCmd.usage },
]

dispatch! : Str, List(Str) => Try({}, _)
dispatch! = |name, args| match name {
	"base64" => Base64Cmd.run!(args)
	"branch" => BranchCmd.run!(args)
	"case" => CaseCmd.run!(args)
	"checksum" => ChecksumCmd.run!(args)
	"clean" => CleanCmd.run!(args)
	"color" => ColorCmd.run!(args)
	"convert" => ConvertCmd.run!(args)
	"cron" => CronCmd.run!(args)
	"date" => DateCmd.run!(args)
	"db" => DbCmd.run!(args)
	"diff" => DiffCmd.run!(args)
	"env" => EnvCmd.run!(args)
	"epoch" => EpochCmd.run!(args)
	"filesize" => FilesizeCmd.run!(args)
	"flatten" => FlattenCmd.run!(args)
	"hash" => HashCmd.run!(args)
	"http" => HttpCmd.run!(args)
	"inspect" => InspectCmd.run!(args)
	"ip" => IpCmd.run!(args)
	"json" => JsonCmd.run!(args)
	"jwt" => JwtCmd.run!(args)
	"password" => PasswordCmd.run!(args)
	"port" => PortCmd.run!(args)
	"qr" => QrCmd.run!(args)
	"regex" => RegexCmd.run!(args)
	"run" => RunCmd.run!(args)
	"tree" => TreeCmd.run!(args)
	"url" => UrlCmd.run!(args)
	"uuid" => UuidCmd.run!(args)
	_ => Err(UnknownCommand(name))
}

help : Str
help = "A collection of utility tools for developers\n\nUsage: ms <COMMAND> [ARGS]\n\nCommands:\n${Str.join_with(commands.map(help_row), "\n")}\n\nOptions:\n  -h, --help     Print help\n  -V, --version  Print version\n\nRun 'ms <COMMAND> --help' to see how a command is used."

help_row : Command -> Str
help_row = |command| "  ${Text.pad_right(command.name, 10, " ")}${command.summary}"

command_help : Str -> Try(Str, [UnknownCommand(Str)])
command_help = |name| match commands.find_first(|command| command.name == name) {
	Ok(command) => Ok("${command.summary}\n\nUsage: ${command.usage}")
	Err(NotFound) => Err(UnknownCommand(name))
}

expect commands.len() == 29
expect help_row({ name: "qr", summary: "Generate QR code as ASCII art", usage: "" }) == "  qr        Generate QR code as ASCII art"
expect command_help("uuid") == Ok("Generate UUID (v4 or v7)\n\nUsage: ms uuid [v4|v7]")
expect command_help("nope") == Err(UnknownCommand("nope"))
