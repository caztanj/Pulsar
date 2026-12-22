#scope_module

allocate_big_int_standalone :: (is_negative: bool, limbs: [] u32) -> *Gc_Big_Int {
    normalized_count := trim_trailing_zero_limbs(limbs);
    push_allocator(context.default_allocator);

    total_size := size_of(Gc_Big_Int) + normalized_count * size_of(u32);
    big_integer := cast(*Gc_Big_Int) alloc(total_size);
    big_integer.magic       = 0;
    big_integer.marked      = false;
    big_integer.is_negative = ifx normalized_count == 0 then false else is_negative;
    big_integer.previous    = null;
    big_integer.next        = null;

    if normalized_count > 0 {
        limbs_pointer := cast(*u32) (big_integer + 1);
        memcpy(limbs_pointer, limbs.data, normalized_count * size_of(u32));
        big_integer.limbs = [] u32.{ count = normalized_count, data = limbs_pointer };
    } else {
        big_integer.limbs = .[];
    }

    return big_integer;
}

allocate_big_int :: (vm: *Vm, is_negative: bool, limbs: [] u32) -> *Gc_Big_Int {
    normalized_count := trim_trailing_zero_limbs(limbs);
    source_data := limbs.data;

    if vm.gc.big_integer_threshold > 0 && vm.gc.allocated_big_integer_count >= vm.gc.big_integer_threshold {
        copied_limbs: [] u32;
        if normalized_count > 0 {
            copied_limbs = NewArray(normalized_count, u32,, temp);
            memcpy(copied_limbs.data, source_data, normalized_count * size_of(u32));
            source_data = copied_limbs.data;
        }
        collect_garbage_major(vm);
    }

    push_allocator(context.default_allocator);

    total_size := size_of(Gc_Big_Int) + normalized_count * size_of(u32);
    big_integer := cast(*Gc_Big_Int) alloc(total_size);
    big_integer.magic       = BIG_INT_GC_MAGIC;
    big_integer.marked      = false;
    big_integer.is_negative = ifx normalized_count == 0 then false else is_negative;
    big_integer.previous    = null;
    big_integer.next        = vm.gc.allocated_big_integers;

    if vm.gc.allocated_big_integers vm.gc.allocated_big_integers.previous = big_integer;
    vm.gc.allocated_big_integers = big_integer;
    vm.gc.allocated_big_integer_count += 1;

    if normalized_count > 0 {
        limbs_pointer := cast(*u32) (big_integer + 1);
        memcpy(limbs_pointer, source_data, normalized_count * size_of(u32));
        big_integer.limbs = [] u32.{ count = normalized_count, data = limbs_pointer };
    } else {
        big_integer.limbs = .[];
    }

    return big_integer;
}

big_int_is_zero :: inline (value: *Gc_Big_Int) -> bool {
    return !value || value.limbs.count == 0;
}

big_int_from_s64 :: (vm: *Vm, value: s64) -> *Gc_Big_Int {
    if value == 0 return allocate_big_int(vm, false, .[]);

    is_negative := value < 0;
    magnitude := ifx is_negative then 0 - cast,no_check(u64) value else cast,no_check(u64) value;
    limbs_buffer: [2] u32;
    limbs_buffer[0] = cast(u32) (magnitude & 0xFFFF_FFFF);
    limbs_buffer[1] = cast(u32) (magnitude >> 32);
    limb_count := ifx limbs_buffer[1] != 0 then 2 else 1;

    return allocate_big_int(vm, is_negative, [] u32.{ count = limb_count, data = limbs_buffer.data });
}

big_int_from_u64 :: (vm: *Vm, value: u64) -> *Gc_Big_Int {
    if value == 0 return allocate_big_int(vm, false, .[]);

    limbs_buffer: [2] u32;
    limbs_buffer[0] = cast(u32) (value & 0xFFFF_FFFF);
    limbs_buffer[1] = cast(u32) (value >> 32);
    limb_count := ifx limbs_buffer[1] != 0 then 2 else 1;

    return allocate_big_int(vm, false, [] u32.{ count = limb_count, data = limbs_buffer.data });
}

big_int_from_float64_limbs :: (number: float64) -> is_negative: bool, limbs: [] u32, ok: bool {
    bits := (cast(*u64) *number).*;
    is_negative := (bits >> 63) != 0;
    biased_exponent := cast(int) ((bits >> 52) & 0x7FF);
    mantissa := bits & 0x000F_FFFF_FFFF_FFFF;
    if biased_exponent == 0x7FF return false, .[], false;
    if biased_exponent == 0 && mantissa == 0 return false, .[], true;

    unbiased_exponent := biased_exponent - 1023;
    if unbiased_exponent < 0 return false, .[], false;

    significand := mantissa | ((cast(u64) 1) << 52);
    shift := unbiased_exponent - 52;

    result_limbs: [..] u32;
    result_limbs.allocator = temp;

    if shift < 0 {
        fraction_mask := ((cast(u64) 1) << cast(u64) (-shift)) - 1;
        if (significand & fraction_mask) != 0 return false, .[], false;
        shifted := significand >> cast(u64) (-shift);
        if shifted != 0 {
            array_add(*result_limbs, cast(u32) (shifted & 0xFFFF_FFFF));
            high_limb := cast(u32) (shifted >> 32);
            if high_limb != 0 array_add(*result_limbs, high_limb);
        }
    } else {
        word_shift := shift / 32;
        bit_shift := shift % 32;
        for 0..word_shift - 1 array_add(*result_limbs, 0);

        if bit_shift == 0 {
            array_add(*result_limbs, cast(u32) (significand & 0xFFFF_FFFF));
            high_limb := cast(u32) (significand >> 32);
            if high_limb != 0 array_add(*result_limbs, high_limb);
        } else {
            low_part := cast(u32) ((significand << cast(u64) bit_shift) & 0xFFFF_FFFF);
            middle_part := cast(u32) ((significand >> cast(u64) (32 - bit_shift)) & 0xFFFF_FFFF);
            high_part := cast(u32) (significand >> cast(u64) (64 - bit_shift));
            array_add(*result_limbs, low_part);
            array_add(*result_limbs, middle_part);
            if high_part != 0 array_add(*result_limbs, high_part);
        }
    }

    normalized_count := trim_trailing_zero_limbs(result_limbs);
    return is_negative, [] u32.{ count = normalized_count, data = result_limbs.data }, true;
}

big_int_from_float64 :: (vm: *Vm, number: float64) -> *Gc_Big_Int, bool {
    is_negative, limbs, ok := big_int_from_float64_limbs(number);
    if !ok return null, false;
    return allocate_big_int(vm, is_negative, limbs), true;
}

big_int_to_float64 :: (value: *Gc_Big_Int) -> float64 {
    if big_int_is_zero(value) return 0.0;

    total_bits := limb_bit_length(value.limbs);
    infinity_value := FLOAT64_INFINITY;
    if total_bits > 1024 {
        return ifx value.is_negative then -infinity_value else infinity_value;
    }

    top_bits: u64 = 0;
    round_bit := false;
    sticky_bit := false;

    if total_bits <= 53 {
        top_bits = cast(u64) value.limbs[0];
        if value.limbs.count > 1 {
            top_bits |= (cast(u64) value.limbs[1]) << 32;
        }
        top_bits <<= cast(u64) (53 - total_bits);
    } else {
        low_bit_index := total_bits - 53;
        low_word := low_bit_index / 32;
        low_offset := low_bit_index % 32;

        top_bits = cast(u64) (value.limbs[low_word] >> cast(u32) low_offset);
        if low_word + 1 < value.limbs.count {
            if low_offset == 0 {
                top_bits |= (cast(u64) value.limbs[low_word + 1]) << 32;
            } else {
                top_bits |= (cast(u64) value.limbs[low_word + 1]) << cast(u64) (32 - low_offset);
            }
        }
        if low_offset > 0 && low_word + 2 < value.limbs.count {
            top_bits |= (cast(u64) value.limbs[low_word + 2]) << cast(u64) (64 - low_offset);
        }
        top_bits &= 0x001F_FFFF_FFFF_FFFF;

        round_bit_index := low_bit_index - 1;
        round_word := round_bit_index / 32;
        round_offset := round_bit_index % 32;
        round_bit = ((value.limbs[round_word] >> cast(u32) round_offset) & 1) != 0;

        if round_offset > 0 {
            mask := ((cast(u32) 1) << cast(u32) round_offset) - 1;
            if (value.limbs[round_word] & mask) != 0 sticky_bit = true;
        }
        if !sticky_bit {
            for word_index: 0..round_word - 1 {
                if value.limbs[word_index] != 0 {
                    sticky_bit = true;
                    break;
                }
            }
        }

        if round_bit && (sticky_bit || (top_bits & 1) != 0) {
            top_bits += 1;
            if top_bits == ((cast(u64) 1) << 53) {
                top_bits >>= 1;
                total_bits += 1;
                if total_bits > 1024 {
                    return ifx value.is_negative then -infinity_value else infinity_value;
                }
            }
        }
    }

    biased_exponent := cast(u64) (total_bits - 1 + 1023);
    bits := (biased_exponent << 52) | (top_bits & 0x000F_FFFF_FFFF_FFFF);
    if value.is_negative bits |= (cast(u64) 1) << 63;

    return (cast(*float64) *bits).*;
}

big_int_to_u64 :: (value: *Gc_Big_Int) -> u64 {
    if big_int_is_zero(value) return 0;

    magnitude: u64 = cast(u64) value.limbs[0];
    if value.limbs.count > 1 {
        magnitude |= (cast(u64) value.limbs[1]) << 32;
    }

    if value.is_negative return 0 - magnitude;
    return magnitude;
}

big_int_to_s64 :: (value: *Gc_Big_Int) -> s64 {
    return cast,no_check(s64) big_int_to_u64(value);
}

parse_string_to_big_int_limbs :: (string_input: string, allow_sign: bool = true) -> is_negative: bool, limbs: [] u32, ok: bool {
    trimmed_string := trim_big_int_string(string_input);
    if trimmed_string.count == 0 return false, .[], allow_sign;

    if trimmed_string.count >= 2 && trimmed_string[0] == #char "0" {
        prefix_character := trimmed_string[1];
        if prefix_character == #char "b" || prefix_character == #char "B" {
            digits := string.{ data = trimmed_string.data + 2, count = trimmed_string.count - 2 };
            if digits.count == 0 return false, .[], false;
            is_negative, result_limbs, ok := parse_radix_digits(digits, 2);
            return is_negative, result_limbs, ok;
        }
        if prefix_character == #char "o" || prefix_character == #char "O" {
            digits := string.{ data = trimmed_string.data + 2, count = trimmed_string.count - 2 };
            if digits.count == 0 return false, .[], false;
            is_negative, result_limbs, ok := parse_radix_digits(digits, 8);
            return is_negative, result_limbs, ok;
        }
        if prefix_character == #char "x" || prefix_character == #char "X" {
            digits := string.{ data = trimmed_string.data + 2, count = trimmed_string.count - 2 };
            if digits.count == 0 return false, .[], false;
            is_negative, result_limbs, ok := parse_radix_digits(digits, 16);
            return is_negative, result_limbs, ok;
        }
    }

    is_negative := false;
    start_index := 0;

    if allow_sign {
        if trimmed_string[0] == #char "-" {
            is_negative = true;
            start_index = 1;
        } else if trimmed_string[0] == #char "+" {
            start_index = 1;
        }
    }

    if start_index >= trimmed_string.count return false, .[], false;
    digits := string.{ data = trimmed_string.data + start_index, count = trimmed_string.count - start_index };
    _, result_limbs, ok := parse_radix_digits(digits, 10);
    if !ok return false, .[], false;

    if result_limbs.count == 0 is_negative = false;
    return is_negative, result_limbs, true;
}

format_big_int_to_string :: (value: *Gc_Big_Int, radix: int = 10) -> string {
    if big_int_is_zero(value) return "0";

    digits := "0123456789abcdefghijklmnopqrstuvwxyz";
    working := copy_limbs_temp(value.limbs);
    reversed_characters: [..] u8;
    reversed_characters.allocator = temp;

    if radix == 10 {
        while working.count > 0 {
            remainder := divide_limbs_in_place_by_u32(*working, 1_000_000_000);
            if working.count > 0 {
                chunk := remainder;
                for 0..8 {
                    array_add(*reversed_characters, cast(u8) (#char "0" + (chunk % 10)));
                    chunk /= 10;
                }
            } else {
                chunk := remainder;
                while chunk > 0 {
                    array_add(*reversed_characters, cast(u8) (#char "0" + (chunk % 10)));
                    chunk /= 10;
                }
            }
        }
    } else {
        radix_u32 := cast(u32) radix;
        while working.count > 0 {
            remainder := divide_limbs_in_place_by_u32(*working, radix_u32);
            array_add(*reversed_characters, digits[remainder]);
        }
    }

    if value.is_negative array_add(*reversed_characters, #char "-");

    output_buffer := cast(*u8) talloc(reversed_characters.count);
    for character_index: 0..reversed_characters.count - 1 {
        output_buffer[character_index] = reversed_characters[reversed_characters.count - 1 - character_index];
    }

    return string.{ count = reversed_characters.count, data = output_buffer };
}

big_int_compare_limbs :: (left: [] u32, right: [] u32) -> int {
    left_count := trim_trailing_zero_limbs(left);
    right_count := trim_trailing_zero_limbs(right);
    if left_count < right_count return -1;
    if left_count > right_count return 1;

    for < index: 0..left_count - 1 {
        if left[index] < right[index] return -1;
        if left[index] > right[index] return 1;
    }

    return 0;
}

big_int_compare_with_limbs :: (left: *Gc_Big_Int, right_negative: bool, right_limbs: [] u32) -> int {
    left_zero := big_int_is_zero(left);
    right_count := trim_trailing_zero_limbs(right_limbs);
    right_zero := right_count == 0;

    if left_zero && right_zero return 0;
    if left_zero return ifx right_negative then 1 else -1;
    if right_zero return ifx left.is_negative then -1 else 1;

    if left.is_negative != right_negative {
        return ifx left.is_negative then -1 else 1;
    }

    magnitude_comparison := big_int_compare_limbs(left.limbs, [] u32.{ count = right_count, data = right_limbs.data });
    if left.is_negative return -magnitude_comparison;
    return magnitude_comparison;
}

big_int_compare :: (left: *Gc_Big_Int, right: *Gc_Big_Int) -> int {
    right_negative := ifx right then right.is_negative else false;
    right_limbs := ifx right then right.limbs else [] u32.{};
    return big_int_compare_with_limbs(left, right_negative, right_limbs);
}

big_int_equals :: (left: *Gc_Big_Int, right: *Gc_Big_Int) -> bool {
    return big_int_compare(left, right) == 0;
}

big_int_compare_number :: (big_integer: *Gc_Big_Int, number: float64) -> ordering: int, is_unordered: bool {
    if isnan(number) return 0, true;
    if isinf(number) return (ifx number > 0.0 then -1 else 1), false;

    if big_int_is_zero(big_integer) {
        if number == 0.0 return 0, false;
        return (ifx number > 0.0 then -1 else 1), false;
    }

    if big_integer.is_negative && number >= 0.0 return -1, false;
    if !big_integer.is_negative && number <= 0.0 return 1, false;

    magnitude := abs(number);
    magnitude_bits := (cast(*u64) *magnitude).*;
    biased_exponent := cast(int) ((magnitude_bits >> 52) & 0x7FF);
    unbiased_exponent := biased_exponent - 1023;
    floored_bits := magnitude_bits;
    if unbiased_exponent < 0 {
        floored_bits = 0;
    } else if unbiased_exponent < 52 {
        fraction_mask := ((cast(u64) 1) << cast(u64) (52 - unbiased_exponent)) - 1;
        floored_bits &= ~fraction_mask;
    }
    floored := (cast(*float64) *floored_bits).*;
    _, float_limbs, _ := big_int_from_float64_limbs(floored);
    magnitude_comparison := big_int_compare_limbs(big_integer.limbs, float_limbs);
    if magnitude_comparison == 0 && magnitude_bits != floored_bits {
        magnitude_comparison = -1;
    }

    if big_integer.is_negative return -magnitude_comparison, false;
    return magnitude_comparison, false;
}

big_int_negate :: (vm: *Vm, value: *Gc_Big_Int) -> *Gc_Big_Int {
    if big_int_is_zero(value) return allocate_big_int(vm, false, .[]);
    return allocate_big_int(vm, !value.is_negative, value.limbs);
}

big_int_add :: (vm: *Vm, left: *Gc_Big_Int, right: *Gc_Big_Int) -> *Gc_Big_Int {
    if big_int_is_zero(left) {
        if big_int_is_zero(right) return allocate_big_int(vm, false, .[]);
        return allocate_big_int(vm, right.is_negative, right.limbs);
    }
    if big_int_is_zero(right) {
        return allocate_big_int(vm, left.is_negative, left.limbs);
    }

    if left.is_negative == right.is_negative {
        result_limbs := add_limbs_temp(left.limbs, right.limbs);
        return allocate_big_int(vm, left.is_negative, result_limbs);
    }

    comparison := big_int_compare_limbs(left.limbs, right.limbs);
    if comparison == 0 return allocate_big_int(vm, false, .[]);
    if comparison > 0 {
        result_limbs := subtract_limbs_temp(left.limbs, right.limbs);
        return allocate_big_int(vm, left.is_negative, result_limbs);
    }

    result_limbs := subtract_limbs_temp(right.limbs, left.limbs);
    return allocate_big_int(vm, right.is_negative, result_limbs);
}

big_int_subtract :: (vm: *Vm, left: *Gc_Big_Int, right: *Gc_Big_Int) -> *Gc_Big_Int {
    if big_int_is_zero(right) {
        if big_int_is_zero(left) return allocate_big_int(vm, false, .[]);
        return allocate_big_int(vm, left.is_negative, left.limbs);
    }
    if big_int_is_zero(left) {
        return allocate_big_int(vm, !right.is_negative, right.limbs);
    }

    if left.is_negative != right.is_negative {
        result_limbs := add_limbs_temp(left.limbs, right.limbs);
        return allocate_big_int(vm, left.is_negative, result_limbs);
    }

    comparison := big_int_compare_limbs(left.limbs, right.limbs);
    if comparison == 0 return allocate_big_int(vm, false, .[]);
    if comparison > 0 {
        result_limbs := subtract_limbs_temp(left.limbs, right.limbs);
        return allocate_big_int(vm, left.is_negative, result_limbs);
    }

    result_limbs := subtract_limbs_temp(right.limbs, left.limbs);
    return allocate_big_int(vm, !left.is_negative, result_limbs);
}

big_int_multiply :: (vm: *Vm, left: *Gc_Big_Int, right: *Gc_Big_Int) -> *Gc_Big_Int {
    if big_int_is_zero(left) || big_int_is_zero(right) return allocate_big_int(vm, false, .[]);

    result_limbs := multiply_limbs_temp(left.limbs, right.limbs);
    return allocate_big_int(vm, left.is_negative != right.is_negative, result_limbs);
}

big_int_divide :: (vm: *Vm, dividend: *Gc_Big_Int, divisor: *Gc_Big_Int) -> *Gc_Big_Int {
    if big_int_is_zero(dividend) return allocate_big_int(vm, false, .[]);
    if big_int_compare_limbs(dividend.limbs, divisor.limbs) < 0 return allocate_big_int(vm, false, .[]);

    quotient_limbs, _ := divide_limbs_temp(dividend.limbs, divisor.limbs);
    return allocate_big_int(vm, dividend.is_negative != divisor.is_negative, quotient_limbs);
}

big_int_modulo :: (vm: *Vm, dividend: *Gc_Big_Int, divisor: *Gc_Big_Int) -> *Gc_Big_Int {
    if big_int_is_zero(dividend) return allocate_big_int(vm, false, .[]);
    if big_int_compare_limbs(dividend.limbs, divisor.limbs) < 0 {
        return allocate_big_int(vm, dividend.is_negative, dividend.limbs);
    }

    _, remainder_limbs := divide_limbs_temp(dividend.limbs, divisor.limbs);
    return allocate_big_int(vm, dividend.is_negative, remainder_limbs);
}

big_int_exponentiate :: (vm: *Vm, base: *Gc_Big_Int, exponent: *Gc_Big_Int) -> *Gc_Big_Int, ok: bool {
    if exponent && exponent.is_negative {
        throw_exception(vm, "RangeError: Exponent must be positive");
        return null, false;
    }
    if big_int_is_zero(exponent) return big_int_from_s64(vm, 1), true;
    if big_int_is_zero(base) return big_int_from_s64(vm, 0), true;

    if base.limbs.count == 1 && base.limbs[0] == 1 {
        if !base.is_negative return big_int_from_s64(vm, 1), true;
        is_odd := (exponent.limbs[0] & 1) != 0;
        return big_int_from_s64(vm, ifx is_odd then -1 else 1), true;
    }

    if exponent.limbs.count > 1 {
        throw_exception(vm, "RangeError: Maximum BigInt size exceeded");
        return null, false;
    }

    exponent_value := cast(u64) exponent.limbs[0];
    base_bits := cast(u64) limb_bit_length(base.limbs);
    if base_bits > 0 && exponent_value > BIG_INT_MAX_BITS / base_bits {
        throw_exception(vm, "RangeError: Maximum BigInt size exceeded");
        return null, false;
    }

    result_negative := base.is_negative && (exponent_value & 1) != 0;
    result_limbs: [..] u32;
    result_limbs.allocator = temp;
    array_add(*result_limbs, 1);

    current_base := copy_limbs_temp(base.limbs);
    remaining_exponent := exponent_value;

    while remaining_exponent > 0 {
        if (remaining_exponent & 1) != 0 {
            next_result := multiply_limbs_temp(result_limbs, current_base);
            result_limbs.count = 0;
            for next_result array_add(*result_limbs, it);
        }
        remaining_exponent >>= 1;
        if remaining_exponent > 0 {
            squared := multiply_limbs_temp(current_base, current_base);
            current_base.count = 0;
            for squared array_add(*current_base, it);
        }
    }

    return allocate_big_int(vm, result_negative, result_limbs), true;
}

big_int_bitwise_not :: (vm: *Vm, value: *Gc_Big_Int) -> *Gc_Big_Int {
    one := big_int_from_s64(vm, 1);
    sum := big_int_add(vm, value, one);
    return big_int_negate(vm, sum);
}

big_int_bitwise_and :: (vm: *Vm, left: *Gc_Big_Int, right: *Gc_Big_Int) -> *Gc_Big_Int {
    return big_int_bitwise_operation(vm, left, right, .AND);
}

big_int_bitwise_or :: (vm: *Vm, left: *Gc_Big_Int, right: *Gc_Big_Int) -> *Gc_Big_Int {
    return big_int_bitwise_operation(vm, left, right, .OR);
}

big_int_bitwise_xor :: (vm: *Vm, left: *Gc_Big_Int, right: *Gc_Big_Int) -> *Gc_Big_Int {
    return big_int_bitwise_operation(vm, left, right, .XOR);
}

big_int_left_shift :: (vm: *Vm, value: *Gc_Big_Int, shift: *Gc_Big_Int) -> *Gc_Big_Int {
    if big_int_is_zero(value) || big_int_is_zero(shift) {
        if big_int_is_zero(value) return allocate_big_int(vm, false, .[]);
        return allocate_big_int(vm, value.is_negative, value.limbs);
    }

    if shift.is_negative {
        positive_shift := allocate_big_int(vm, false, shift.limbs);
        return big_int_right_shift(vm, value, positive_shift);
    }

    if shift.limbs.count > 1 {
        throw_exception(vm, "RangeError: Maximum BigInt size exceeded");
        return null;
    }

    shift_amount := cast(u64) shift.limbs[0];
    current_bits := cast(u64) limb_bit_length(value.limbs);
    if current_bits + shift_amount > BIG_INT_MAX_BITS {
        throw_exception(vm, "RangeError: Maximum BigInt size exceeded");
        return null;
    }

    result_limbs := shift_limbs_left_temp(value.limbs, cast(int) shift_amount);
    return allocate_big_int(vm, value.is_negative, result_limbs);
}

big_int_right_shift :: (vm: *Vm, value: *Gc_Big_Int, shift: *Gc_Big_Int) -> *Gc_Big_Int {
    if big_int_is_zero(value) || big_int_is_zero(shift) {
        if big_int_is_zero(value) return allocate_big_int(vm, false, .[]);
        return allocate_big_int(vm, value.is_negative, value.limbs);
    }

    if shift.is_negative {
        positive_shift := allocate_big_int(vm, false, shift.limbs);
        return big_int_left_shift(vm, value, positive_shift);
    }

    current_bits := cast(u64) limb_bit_length(value.limbs);
    if shift.limbs.count > 1 || cast(u64) shift.limbs[0] >= current_bits {
        return big_int_from_s64(vm, ifx value.is_negative then -1 else 0);
    }

    shift_amount := cast(int) shift.limbs[0];
    result_limbs, dropped_nonzero := shift_limbs_right_temp(value.limbs, shift_amount);
    if value.is_negative && dropped_nonzero {
        one_limb: [1] u32 = .[ 1 ];
        incremented := add_limbs_temp(result_limbs, one_limb);
        return allocate_big_int(vm, true, incremented);
    }

    return allocate_big_int(vm, value.is_negative, result_limbs);
}

Gc_Big_Int :: struct {
    magic:       u32;
    marked:      bool;
    is_negative: bool;
    previous:    *Gc_Big_Int;
    next:        *Gc_Big_Int;
    limbs:       [] u32;
}

BIG_INT_GC_MAGIC :: 0x42494749;

#scope_file

big_int_bitwise_operation :: (vm: *Vm, left: *Gc_Big_Int, right: *Gc_Big_Int, operation: Bitwise_Operation) -> *Gc_Big_Int {
    left_negative := ifx left then left.is_negative else false;
    right_negative := ifx right then right.is_negative else false;
    left_limbs := ifx left then left.limbs else [] u32.{};
    right_limbs := ifx right then right.limbs else [] u32.{};

    left_sign_word: u32 = ifx left_negative then cast(u32) 0xFFFF_FFFF else cast(u32) 0;
    right_sign_word: u32 = ifx right_negative then cast(u32) 0xFFFF_FFFF else cast(u32) 0;

    result_sign_word: u32 = 0;
    if #complete operation == {
        case .AND; result_sign_word = left_sign_word & right_sign_word;
        case .OR;  result_sign_word = left_sign_word | right_sign_word;
        case .XOR; result_sign_word = left_sign_word ^ right_sign_word;
    }
    result_negative := result_sign_word != 0;

    word_count := max(left_limbs.count, right_limbs.count) + 1;
    left_twos := to_twos_complement_limbs_temp(left_limbs, left_negative, word_count);
    right_twos := to_twos_complement_limbs_temp(right_limbs, right_negative, word_count);

    result_limbs := NewArray(word_count, u32,, temp);
    for index: 0..word_count - 1 {
        if #complete operation == {
            case .AND; result_limbs[index] = left_twos[index] & right_twos[index];
            case .OR;  result_limbs[index] = left_twos[index] | right_twos[index];
            case .XOR; result_limbs[index] = left_twos[index] ^ right_twos[index];
        }
    }

    if result_negative {
        negate_twos_complement_in_place(result_limbs);
    }

    return allocate_big_int(vm, result_negative, result_limbs);
}

to_twos_complement_limbs_temp :: (limbs: [] u32, is_negative: bool, length: int) -> [] u32 {
    result := NewArray(length, u32,, temp);
    if !is_negative {
        for index: 0..limbs.count - 1 {
            result[index] = limbs[index];
        }
        return result;
    }

    carry: u64 = 1;
    for index: 0..length - 1 {
        source_limb: u32 = ifx index < limbs.count then limbs[index] else 0;
        sum := cast(u64) (~source_limb) + carry;
        result[index] = cast(u32) (sum & 0xFFFF_FFFF);
        carry = sum >> 32;
    }
    return result;
}

negate_twos_complement_in_place :: (limbs: [] u32) {
    carry: u64 = 1;
    for index: 0..limbs.count - 1 {
        sum := cast(u64) (~limbs[index]) + carry;
        limbs[index] = cast(u32) (sum & 0xFFFF_FFFF);
        carry = sum >> 32;
    }
}

trim_trailing_zero_limbs :: inline (limbs: [] u32) -> int {
    count := limbs.count;
    while count > 0 && limbs[count - 1] == 0 {
        count -= 1;
    }
    return count;
}

copy_limbs_temp :: (limbs: [] u32) -> [..] u32 {
    result: [..] u32;
    result.allocator = temp;
    normalized_count := trim_trailing_zero_limbs(limbs);
    for index: 0..normalized_count - 1 {
        array_add(*result, limbs[index]);
    }
    return result;
}

leading_zero_count_u32 :: (value: u32) -> int {
    if value == 0 return 32;
    count := 0;
    current := value;
    while (current & 0x8000_0000) == 0 {
        count += 1;
        current <<= 1;
    }
    return count;
}

limb_bit_length :: (limbs: [] u32) -> int {
    count := trim_trailing_zero_limbs(limbs);
    if count == 0 return 0;
    return (count - 1) * 32 + (32 - leading_zero_count_u32(limbs[count - 1]));
}

trim_big_int_string :: (input: string) -> string {
    start_index := 0;
    end_index := input.count;

    while start_index < end_index {
        byte_count := big_int_whitespace_byte_count(input.data + start_index, input.data + end_index);
        if byte_count == 0 break;
        start_index += byte_count;
    }

    while end_index > start_index {
        character := input[end_index - 1];
        if character == #char " " || character == #char "\t" || character == #char "\n" || character == #char "\r" || character == 0x0B || character == 0x0C {
            end_index -= 1;
            continue;
        }
        if end_index - start_index >= 2 && input[end_index - 2] == 0xC2 && input[end_index - 1] == 0xA0 {
            end_index -= 2;
            continue;
        }
        if end_index - start_index >= 3 {
            first := input[end_index - 3];
            second := input[end_index - 2];
            third := input[end_index - 1];
            if (first == 0xE1 && second == 0x9A && third == 0x80) ||
               (first == 0xE2 && second == 0x80 && ((third >= 0x80 && third <= 0x8A) || third == 0xA8 || third == 0xA9 || third == 0xAF)) ||
               (first == 0xE2 && second == 0x81 && third == 0x9F) ||
               (first == 0xE3 && second == 0x80 && third == 0x80) ||
               (first == 0xEF && second == 0xBB && third == 0xBF) {
                end_index -= 3;
                continue;
            }
        }
        break;
    }

    return string.{ count = end_index - start_index, data = input.data + start_index };
}

big_int_whitespace_byte_count :: (pointer: *u8, end_pointer: *u8) -> int {
    if pointer >= end_pointer return 0;
    character := pointer.*;
    if character == #char " " || character == #char "\t" || character == #char "\n" || character == #char "\r" || character == 0x0B || character == 0x0C return 1;
    if character == 0xC2 && pointer + 1 < end_pointer && (pointer + 1).* == 0xA0 return 2;
    if pointer + 2 < end_pointer {
        second := (pointer + 1).*;
        third := (pointer + 2).*;
        if character == 0xE1 && second == 0x9A && third == 0x80 return 3;
        if character == 0xE2 {
            if second == 0x80 && ((third >= 0x80 && third <= 0x8A) || third == 0xA8 || third == 0xA9 || third == 0xAF) return 3;
            if second == 0x81 && third == 0x9F return 3;
        }
        if character == 0xE3 && second == 0x80 && third == 0x80 return 3;
        if character == 0xEF && second == 0xBB && third == 0xBF return 3;
    }
    return 0;
}

parse_radix_digits :: (digits: string, radix: u32) -> is_negative: bool, limbs: [] u32, ok: bool {
    result_limbs: [..] u32;
    result_limbs.allocator = temp;

    for index: 0..digits.count - 1 {
        character := digits[index];
        digit_value: u32 = 0;
        if character >= #char "0" && character <= #char "9" {
            digit_value = cast(u32) (character - #char "0");
        } else if character >= #char "a" && character <= #char "f" {
            digit_value = cast(u32) (character - #char "a" + 10);
        } else if character >= #char "A" && character <= #char "F" {
            digit_value = cast(u32) (character - #char "A" + 10);
        } else {
            return false, .[], false;
        }

        if digit_value >= radix return false, .[], false;
        multiply_limbs_by_u32_and_add(*result_limbs, radix, digit_value);
    }

    normalized_count := trim_trailing_zero_limbs(result_limbs);
    return false, [] u32.{ count = normalized_count, data = result_limbs.data }, true;
}

multiply_limbs_by_u32_and_add :: (limbs: *[..] u32, multiplier: u32, addend: u32) {
    carry: u64 = cast(u64) addend;
    multiplier_64 := cast(u64) multiplier;

    for index: 0..limbs.count - 1 {
        product := cast(u64) (limbs.*)[index] * multiplier_64 + carry;
        (limbs.*)[index] = cast(u32) (product & 0xFFFF_FFFF);
        carry = product >> 32;
    }

    if carry != 0 {
        array_add(limbs, cast(u32) carry);
    }
}

divide_limbs_in_place_by_u32 :: (limbs: *[..] u32, divisor: u32) -> u32 {
    remainder: u64 = 0;
    divisor_64 := cast(u64) divisor;

    for < index: 0..limbs.count - 1 {
        current := (remainder << 32) | cast(u64) (limbs.*)[index];
        (limbs.*)[index] = cast(u32) (current / divisor_64);
        remainder = current % divisor_64;
    }

    while limbs.count > 0 && (limbs.*)[limbs.count - 1] == 0 {
        limbs.count -= 1;
    }

    return cast(u32) remainder;
}

add_limbs_temp :: (left: [] u32, right: [] u32) -> [] u32 {
    maximum_count := max(left.count, right.count);
    result := NewArray(maximum_count + 1, u32,, temp);
    carry: u64 = 0;

    for index: 0..maximum_count - 1 {
        left_limb: u64 = ifx index < left.count then cast(u64) left[index] else 0;
        right_limb: u64 = ifx index < right.count then cast(u64) right[index] else 0;
        sum := left_limb + right_limb + carry;
        result[index] = cast(u32) (sum & 0xFFFF_FFFF);
        carry = sum >> 32;
    }

    result[maximum_count] = cast(u32) carry;
    normalized_count := trim_trailing_zero_limbs(result);
    return [] u32.{ count = normalized_count, data = result.data };
}

subtract_limbs_temp :: (left: [] u32, right: [] u32) -> [] u32 {
    result := NewArray(left.count, u32,, temp);
    borrow: s64 = 0;

    for index: 0..left.count - 1 {
        left_limb := cast(s64) left[index];
        right_limb: s64 = ifx index < right.count then cast(s64) right[index] else 0;
        difference := left_limb - right_limb - borrow;
        if difference < 0 {
            difference += 0x1_0000_0000;
            borrow = 1;
        } else {
            borrow = 0;
        }
        result[index] = cast(u32) difference;
    }

    normalized_count := trim_trailing_zero_limbs(result);
    return [] u32.{ count = normalized_count, data = result.data };
}

multiply_limbs_temp :: (left: [] u32, right: [] u32) -> [] u32 {
    left_count := trim_trailing_zero_limbs(left);
    right_count := trim_trailing_zero_limbs(right);
    if left_count == 0 || right_count == 0 return .[];

    result := NewArray(left_count + right_count, u32,, temp);

    for left_index: 0..left_count - 1 {
        left_limb := cast(u64) left[left_index];
        if left_limb == 0 continue;
        carry: u64 = 0;
        for right_index: 0..right_count - 1 {
            product := cast(u64) result[left_index + right_index] + left_limb * cast(u64) right[right_index] + carry;
            result[left_index + right_index] = cast(u32) (product & 0xFFFF_FFFF);
            carry = product >> 32;
        }
        result[left_index + right_count] = cast(u32) (cast(u64) result[left_index + right_count] + carry);
    }

    normalized_count := trim_trailing_zero_limbs(result);
    return [] u32.{ count = normalized_count, data = result.data };
}

shift_limbs_left_temp :: (limbs: [] u32, shift_amount: int) -> [] u32 {
    source_count := trim_trailing_zero_limbs(limbs);
    if source_count == 0 return .[];
    if shift_amount == 0 {
        copied := NewArray(source_count, u32,, temp);
        memcpy(copied.data, limbs.data, source_count * size_of(u32));
        return copied;
    }

    word_shift := shift_amount / 32;
    bit_shift := shift_amount % 32;
    result_count := source_count + word_shift + (ifx bit_shift > 0 then 1 else 0);
    result := NewArray(result_count, u32,, temp);

    if bit_shift == 0 {
        for index: 0..source_count - 1 {
            result[index + word_shift] = limbs[index];
        }
    } else {
        carry: u32 = 0;
        for index: 0..source_count - 1 {
            current := limbs[index];
            result[index + word_shift] = (current << cast(u32) bit_shift) | carry;
            carry = current >> cast(u32) (32 - bit_shift);
        }
        result[source_count + word_shift] = carry;
    }

    normalized_count := trim_trailing_zero_limbs(result);
    return [] u32.{ count = normalized_count, data = result.data };
}

shift_limbs_right_temp :: (limbs: [] u32, shift_amount: int) -> [] u32, dropped_nonzero: bool {
    source_count := trim_trailing_zero_limbs(limbs);
    if source_count == 0 return .[], false;

    word_shift := shift_amount / 32;
    bit_shift := shift_amount % 32;
    if word_shift >= source_count return .[], true;

    dropped_nonzero := false;
    for index: 0..word_shift - 1 {
        if limbs[index] != 0 {
            dropped_nonzero = true;
            break;
        }
    }
    if !dropped_nonzero && bit_shift > 0 {
        mask := ((cast(u32) 1) << cast(u32) bit_shift) - 1;
        if (limbs[word_shift] & mask) != 0 dropped_nonzero = true;
    }

    result_count := source_count - word_shift;
    result := NewArray(result_count, u32,, temp);

    if bit_shift == 0 {
        for index: 0..result_count - 1 {
            result[index] = limbs[index + word_shift];
        }
    } else {
        for index: 0..result_count - 1 {
            current := limbs[index + word_shift] >> cast(u32) bit_shift;
            if index + word_shift + 1 < source_count {
                current |= limbs[index + word_shift + 1] << cast(u32) (32 - bit_shift);
            }
            result[index] = current;
        }
    }

    normalized_count := trim_trailing_zero_limbs(result);
    return [] u32.{ count = normalized_count, data = result.data }, dropped_nonzero;
}

divide_limbs_temp :: (dividend: [] u32, divisor: [] u32) -> quotient: [] u32, remainder: [] u32 {
    dividend_count := trim_trailing_zero_limbs(dividend);
    divisor_count := trim_trailing_zero_limbs(divisor);

    if dividend_count < divisor_count {
        remainder_copy := NewArray(dividend_count, u32,, temp);
        if dividend_count > 0 memcpy(remainder_copy.data, dividend.data, dividend_count * size_of(u32));
        return .[], remainder_copy;
    }

    if divisor_count == 1 {
        quotient := NewArray(dividend_count, u32,, temp);
        divisor_64 := cast(u64) divisor[0];
        remainder_64: u64 = 0;

        for < index: 0..dividend_count - 1 {
            current := (remainder_64 << 32) | cast(u64) dividend[index];
            quotient[index] = cast(u32) (current / divisor_64);
            remainder_64 = current % divisor_64;
        }

        quotient_count := trim_trailing_zero_limbs(quotient);
        if remainder_64 == 0 return [] u32.{ count = quotient_count, data = quotient.data }, .[];
        remainder_array := NewArray(1, u32,, temp);
        remainder_array[0] = cast(u32) remainder_64;
        return [] u32.{ count = quotient_count, data = quotient.data }, remainder_array;
    }

    shift := leading_zero_count_u32(divisor[divisor_count - 1]);
    normalized_divisor := shift_limbs_left_temp([] u32.{ count = divisor_count, data = divisor.data }, shift);
    shifted_dividend := shift_limbs_left_temp([] u32.{ count = dividend_count, data = dividend.data }, shift);

    working_dividend := NewArray(dividend_count + 1, u32,, temp);
    for index: 0..shifted_dividend.count - 1 {
        working_dividend[index] = shifted_dividend[index];
    }

    quotient_length := dividend_count - divisor_count + 1;
    quotient := NewArray(quotient_length, u32,, temp);
    top_divisor := cast(u64) normalized_divisor[divisor_count - 1];
    second_divisor := cast(u64) normalized_divisor[divisor_count - 2];

    for < quotient_index: 0..quotient_length - 1 {
        numerator := ((cast(u64) working_dividend[quotient_index + divisor_count]) << 32) | cast(u64) working_dividend[quotient_index + divisor_count - 1];
        estimated_quotient := numerator / top_divisor;
        estimated_remainder := numerator % top_divisor;

        while estimated_quotient >= 0x1_0000_0000 || estimated_quotient * second_divisor > ((estimated_remainder << 32) | cast(u64) working_dividend[quotient_index + divisor_count - 2]) {
            estimated_quotient -= 1;
            estimated_remainder += top_divisor;
            if estimated_remainder >= 0x1_0000_0000 break;
        }

        carry: u64 = 0;
        borrow: s64 = 0;
        for divisor_index: 0..divisor_count - 1 {
            product := estimated_quotient * cast(u64) normalized_divisor[divisor_index] + carry;
            carry = product >> 32;
            low_product := cast(s64) (product & 0xFFFF_FFFF);
            difference := cast(s64) working_dividend[quotient_index + divisor_index] - low_product - borrow;
            if difference < 0 {
                difference += 0x1_0000_0000;
                borrow = 1;
            } else {
                borrow = 0;
            }
            working_dividend[quotient_index + divisor_index] = cast(u32) difference;
        }

        top_difference := cast(s64) working_dividend[quotient_index + divisor_count] - cast(s64) carry - borrow;
        if top_difference < 0 {
            estimated_quotient -= 1;
            add_carry: u64 = 0;
            for divisor_index: 0..divisor_count - 1 {
                sum := cast(u64) working_dividend[quotient_index + divisor_index] + cast(u64) normalized_divisor[divisor_index] + add_carry;
                working_dividend[quotient_index + divisor_index] = cast(u32) (sum & 0xFFFF_FFFF);
                add_carry = sum >> 32;
            }
            working_dividend[quotient_index + divisor_count] = cast,trunc(u32) (top_difference + cast(s64) add_carry);
        } else {
            working_dividend[quotient_index + divisor_count] = cast(u32) top_difference;
        }

        quotient[quotient_index] = cast(u32) estimated_quotient;
    }

    remainder_slice, _ := shift_limbs_right_temp([] u32.{ count = divisor_count, data = working_dividend.data }, shift);
    quotient_count := trim_trailing_zero_limbs(quotient);
    return [] u32.{ count = quotient_count, data = quotient.data }, remainder_slice;
}

Bitwise_Operation :: enum {
    AND;
    OR;
    XOR;
}

BIG_INT_MAX_BITS :: 1_000_000;
