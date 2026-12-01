## Line-based diffing: the shortest edit script between two texts, grouped into hunks.
LineDiff :: [].{
	Change : [Equal(Str), Delete(Str), Insert(Str)]

	## The edits that turn `old` into `new`, found through their longest common subsequence.
	changes : List(Str), List(Str) -> List(Change)
	changes = |old, new| {
		table = lcs_table(old, new)
		var $script = []
		var $i = 0
		var $j = 0

		while $i < old.len() and $j < new.len() {
			old_line = old.get($i) ?? ""
			new_line = new.get($j) ?? ""

			if old_line == new_line {
				$script = $script.append(Equal(old_line))
				$i = $i + 1
				$j = $j + 1
			} else if lcs_len(table, $i + 1, $j) >= lcs_len(table, $i, $j + 1) {
				$script = $script.append(Delete(old_line))
				$i = $i + 1
			} else {
				$script = $script.append(Insert(new_line))
				$j = $j + 1
			}
		}

		$script
			.concat(old.drop_first($i).map(|line| Delete(line)))
			.concat(new.drop_first($j).map(|line| Insert(line)))
	}

	## Split an edit script into hunks: each run of edits with up to `context`
	## unchanged lines around it. Runs closer than two contexts share a hunk.
	hunks : List(Change), U64 -> List(List(Change))
	hunks = |all_changes, context| {
		var $groups = []
		var $current = []
		var $pending = []

		for change in all_changes {
			match change {
				Equal(_) => {
					$pending = $pending.append(change)
					if !$current.is_empty() and $pending.len() > context * 2 {
						$groups = $groups.append($current.concat($pending.take_first(context)))
						$current = []
					}
				}
				_ => {
					leading = if $current.is_empty() { $pending.take_last(context) } else { $pending }
					$current = $current.concat(leading).append(change)
					$pending = []
				}
			}
		}

		if $current.is_empty() {
			$groups
		} else {
			$groups.append($current.concat($pending.take_first(context)))
		}
	}
}

## `table[i][j]` is the length of the longest common subsequence of `old[i..]` and `new[j..]`.
lcs_table : List(Str), List(Str) -> List(List(U32))
lcs_table = |old, new| {
	last_row = List.repeat(0, new.len() + 1)

	old.rev().fold([last_row], |rows, old_line| {
		below = rows.first() ?? last_row
		rows.prepend(lcs_row(old_line, new, below))
	})
}

## One table row, filled right to left because each cell needs its right neighbour.
lcs_row : Str, List(Str), List(U32) -> List(U32)
lcs_row = |old_line, new, below| {
	var $reversed = [0]
	var $right = 0
	var $j = new.len()

	while $j > 0 {
		$j = $j - 1
		diagonal = below.get($j + 1) ?? 0
		down = below.get($j) ?? 0
		cell = if new.get($j) == Ok(old_line) { diagonal + 1 } else { down.max($right) }

		$reversed = $reversed.append(cell)
		$right = cell
	}

	$reversed.rev()
}

lcs_len : List(List(U32)), U64, U64 -> U32
lcs_len = |table, i, j| {
	row = table.get(i) ?? []
	row.get(j) ?? 0
}

expect LineDiff.changes(["a", "b", "c"], ["a", "x", "c"]) == [Equal("a"), Delete("b"), Insert("x"), Equal("c")]
expect LineDiff.changes([], ["new"]) == [Insert("new")]
expect LineDiff.changes(["old"], []) == [Delete("old")]
expect LineDiff.changes(["same"], ["same"]) == [Equal("same")]

expect {
	script = [Equal("1"), Equal("2"), Delete("x"), Equal("3"), Equal("4"), Equal("5"), Insert("y"), Equal("6")]

	LineDiff.hunks(script, 1) == [
		[Equal("2"), Delete("x"), Equal("3")],
		[Equal("5"), Insert("y"), Equal("6")],
	]
}

expect LineDiff.hunks([Equal("a"), Equal("b")], 3) == []
