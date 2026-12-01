## Reed-Solomon error correction over GF(2^8) with the QR code polynomial 0x11D.
ReedSolomon :: [].{
	## The generator polynomial for `degree` error correction bytes: the product of
	## `(x - 2^i)` for i below `degree`. Coefficients run from high to low order
	## and the leading 1 is left out.
	generator : U64 -> List(U8)
	generator = |degree| {
		var $coefficients = List.repeat(0, degree - 1).append(1)
		var $root = 1
		var $step = 0

		while $step < degree {
			root = $root
			shifted = $coefficients.drop_first(1).append(0)
			$coefficients = $coefficients.map2(shifted, |coefficient, next| multiply(coefficient, root).bitwise_xor(next))
			$root = multiply(root, 2)
			$step = $step + 1
		}

		$coefficients
	}

	## The error correction bytes for `data`: the remainder of dividing it by `divisor`.
	remainder : List(U8), List(U8) -> List(U8)
	remainder = |data, divisor|
		data.fold(
			List.repeat(0, divisor.len()),
			|result, byte| {
				factor = byte.bitwise_xor(result.first() ?? 0)
				shifted = result.drop_first(1).append(0)
				shifted.map2(divisor, |value, coefficient| value.bitwise_xor(multiply(coefficient, factor)))
			},
		)

	## Multiply two field elements (Russian peasant multiplication, reducing as it goes).
	multiply : U8, U8 -> U8
	multiply = |x, y| {
		var $product = 0.U16

		for bit in [7, 6, 5, 4, 3, 2, 1, 0] {
			doubled = $product.shl_wrap(1)
			reduced = if doubled >= 0x100 { doubled.bitwise_xor(0x11D) } else { doubled }
			$product = if y.shr_zf_wrap(bit).bitwise_and(1) == 1 { reduced.bitwise_xor(x.to_u16()) } else { reduced }
		}

		$product.to_u8_wrap()
	}
}

expect ReedSolomon.multiply(2, 3) == 6
expect ReedSolomon.multiply(0x80, 2) == 0x1D
expect ReedSolomon.generator(7) == [127, 122, 154, 164, 11, 68, 117]

# "HELLO WORLD" as a version 1-M symbol, the worked example from the QR code tutorials.
expect {
	data = [32, 91, 11, 120, 209, 114, 220, 77, 67, 64, 236, 17, 236, 17, 236, 17]
	ReedSolomon.remainder(data, ReedSolomon.generator(10)) == [196, 35, 39, 119, 235, 215, 231, 226, 93, 23]
}
