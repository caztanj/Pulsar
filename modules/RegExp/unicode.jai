#scope_module

decode_utf8_forward :: (input: string, byte_index: int) -> codepoint: u32, byte_length: int #no_abc {
    first_byte := input.data[byte_index];
    if first_byte < 0x80 {
        return cast(u32) first_byte, 1;
    }

    remaining := input.count - byte_index;

    if (first_byte & 0xE0) == 0xC0 && remaining >= 2 {
        second_byte := input.data[byte_index + 1];
        if (second_byte & 0xC0) == 0x80 {
            codepoint := (cast(u32) (first_byte & 0x1F) << 6) | cast(u32) (second_byte & 0x3F);
            if codepoint >= 0x80 return codepoint, 2;
        }
    } else if (first_byte & 0xF0) == 0xE0 && remaining >= 3 {
        second_byte := input.data[byte_index + 1];
        third_byte := input.data[byte_index + 2];
        if (second_byte & 0xC0) == 0x80 && (third_byte & 0xC0) == 0x80 {
            codepoint := (cast(u32) (first_byte & 0x0F) << 12) |
                         (cast(u32) (second_byte & 0x3F) << 6) |
                         cast(u32) (third_byte & 0x3F);
            if codepoint >= 0x800 return codepoint, 3;
        }
    } else if (first_byte & 0xF8) == 0xF0 && remaining >= 4 {
        second_byte := input.data[byte_index + 1];
        third_byte := input.data[byte_index + 2];
        fourth_byte := input.data[byte_index + 3];
        if (second_byte & 0xC0) == 0x80 && (third_byte & 0xC0) == 0x80 && (fourth_byte & 0xC0) == 0x80 {
            codepoint := (cast(u32) (first_byte & 0x07) << 18) |
                         (cast(u32) (second_byte & 0x3F) << 12) |
                         (cast(u32) (third_byte & 0x3F) << 6) |
                         cast(u32) (fourth_byte & 0x3F);
            if codepoint >= 0x10000 && codepoint <= 0x10FFFF return codepoint, 4;
        }
    }

    return cast(u32) first_byte, 1;
}

decode_utf8_backward :: (input: string, end_index: int) -> codepoint: u32, byte_length: int #no_abc {
    last_byte := input.data[end_index - 1];
    if last_byte < 0x80 {
        return cast(u32) last_byte, 1;
    }

    start_index := end_index - 1;
    steps := 1;
    while start_index > 0 && steps < 4 && (input.data[start_index] & 0xC0) == 0x80 {
        start_index -= 1;
        steps += 1;
    }

    codepoint, byte_length := decode_utf8_forward(input, start_index);
    if start_index + byte_length == end_index {
        return codepoint, byte_length;
    }

    return cast(u32) last_byte, 1;
}

encode_utf8 :: (codepoint: u32, output: *[4] u8) -> int {
    if codepoint <= 0x7F {
        output.*[0] = cast(u8) codepoint;
        return 1;
    }
    if codepoint <= 0x7FF {
        output.*[0] = cast(u8) (0xC0 | (codepoint >> 6));
        output.*[1] = cast(u8) (0x80 | (codepoint & 0x3F));
        return 2;
    }
    if codepoint <= 0xFFFF {
        output.*[0] = cast(u8) (0xE0 | (codepoint >> 12));
        output.*[1] = cast(u8) (0x80 | ((codepoint >> 6) & 0x3F));
        output.*[2] = cast(u8) (0x80 | (codepoint & 0x3F));
        return 3;
    }
    if codepoint <= 0x10FFFF {
        output.*[0] = cast(u8) (0xF0 | (codepoint >> 18));
        output.*[1] = cast(u8) (0x80 | ((codepoint >> 12) & 0x3F));
        output.*[2] = cast(u8) (0x80 | ((codepoint >> 6) & 0x3F));
        output.*[3] = cast(u8) (0x80 | (codepoint & 0x3F));
        return 4;
    }

    output.*[0] = 0xEF;
    output.*[1] = 0xBF;
    output.*[2] = 0xBD;
    return 3;
}

is_ascii_word_byte :: inline (byte_value: u8) -> bool {
    return (byte_value >= #char "a" && byte_value <= #char "z") ||
           (byte_value >= #char "A" && byte_value <= #char "Z") ||
           (byte_value >= #char "0" && byte_value <= #char "9") ||
           byte_value == #char "_";
}

is_ecmascript_line_terminator :: inline (codepoint: u32) -> bool {
    return codepoint == 0x0A || codepoint == 0x0D || codepoint == 0x2028 || codepoint == 0x2029;
}

is_ecmascript_whitespace :: inline (codepoint: u32) -> bool {
    if codepoint <= 0x20 {
        return codepoint == 0x09 || codepoint == 0x0A || codepoint == 0x0B || codepoint == 0x0C || codepoint == 0x0D || codepoint == 0x20;
    }
    if codepoint == 0x00A0 || codepoint == 0x1680 || codepoint == 0x2028 || codepoint == 0x2029 || codepoint == 0x202F || codepoint == 0x205F || codepoint == 0x3000 || codepoint == 0xFEFF {
        return true;
    }
    return codepoint >= 0x2000 && codepoint <= 0x200A;
}

fold_codepoint :: (codepoint: u32, unicode_mode: bool) -> u32 {
    if codepoint >= #char "A" && codepoint <= #char "Z" {
        return codepoint + 32;
    }
    if codepoint < 0x80 {
        return codepoint;
    }
    if unicode_mode {
        if codepoint == 0x017F return #char "s";
        if codepoint == 0x212A return #char "k";
        if codepoint == 0x03C2 return 0x03C3;
        if codepoint == 0x0345 return 0x03B9;
    }
    if codepoint >= 0x00C0 && codepoint <= 0x00D6 return codepoint + 32;
    if codepoint >= 0x00D8 && codepoint <= 0x00DE return codepoint + 32;
    if codepoint >= 0x0100 && codepoint <= 0x012E && (codepoint & 1) == 0 return codepoint + 1;
    if codepoint >= 0x0132 && codepoint <= 0x0136 && (codepoint & 1) == 0 return codepoint + 1;
    if codepoint >= 0x0139 && codepoint <= 0x0147 && (codepoint & 1) == 1 return codepoint + 1;
    if codepoint >= 0x014A && codepoint <= 0x0176 && (codepoint & 1) == 0 return codepoint + 1;
    if codepoint == 0x0178 return 0x00FF;
    if codepoint >= 0x0179 && codepoint <= 0x017D && (codepoint & 1) == 1 return codepoint + 1;
    if codepoint >= 0x0391 && codepoint <= 0x03A1 return codepoint + 32;
    if codepoint >= 0x03A3 && codepoint <= 0x03AB return codepoint + 32;
    if codepoint >= 0x0400 && codepoint <= 0x040F return codepoint + 80;
    if codepoint >= 0x0410 && codepoint <= 0x042F return codepoint + 32;
    return codepoint;
}

append_case_folded_ranges :: (ranges: *[..] Codepoint_Range, low: u32, high: u32, unicode_mode: bool) {
    if low > high return;

    if low == high {
        append_single_folded_codepoint(ranges, low, unicode_mode);
        return;
    }

    array_add(ranges, .{ low = low, high = high });

    if low <= #char "Z" && high >= #char "A" {
        overlap_low := max(low, cast(u32) #char "A");
        overlap_high := min(high, cast(u32) #char "Z");
        array_add(ranges, .{ low = overlap_low + 32, high = overlap_high + 32 });
    }
    if low <= #char "z" && high >= #char "a" {
        overlap_low := max(low, cast(u32) #char "a");
        overlap_high := min(high, cast(u32) #char "z");
        array_add(ranges, .{ low = overlap_low - 32, high = overlap_high - 32 });
    }

    if unicode_mode {
        if low <= #char "s" && high >= #char "s" array_add(ranges, .{ low = 0x017F, high = 0x017F });
        if low <= #char "S" && high >= #char "S" array_add(ranges, .{ low = 0x017F, high = 0x017F });
        if low <= 0x017F && high >= 0x017F {
            array_add(ranges, .{ low = #char "s", high = #char "s" });
            array_add(ranges, .{ low = #char "S", high = #char "S" });
        }
        if low <= #char "k" && high >= #char "k" array_add(ranges, .{ low = 0x212A, high = 0x212A });
        if low <= #char "K" && high >= #char "K" array_add(ranges, .{ low = 0x212A, high = 0x212A });
        if low <= 0x212A && high >= 0x212A {
            array_add(ranges, .{ low = #char "k", high = #char "k" });
            array_add(ranges, .{ low = #char "K", high = #char "K" });
        }
    }

    if high >= 0x00C0 && low <= 0x044F {
        upper_low := max(low, cast(u32) 0x00C0);
        upper_high := min(high, cast(u32) 0x044F);
        if upper_high - upper_low <= 1024 {
            codepoint := upper_low;
            while codepoint <= upper_high {
                append_single_folded_codepoint(ranges, codepoint, unicode_mode);
                codepoint += 1;
            }
        } else {
            append_block_case_fold(ranges, upper_low, upper_high, 0x00C0, 0x00D6, 32);
            append_block_case_fold(ranges, upper_low, upper_high, 0x00E0, 0x00F6, -32);
            append_block_case_fold(ranges, upper_low, upper_high, 0x00D8, 0x00DE, 32);
            append_block_case_fold(ranges, upper_low, upper_high, 0x00F8, 0x00FE, -32);
            append_block_case_fold(ranges, upper_low, upper_high, 0x0391, 0x03A1, 32);
            append_block_case_fold(ranges, upper_low, upper_high, 0x03B1, 0x03C1, -32);
            append_block_case_fold(ranges, upper_low, upper_high, 0x03A3, 0x03AB, 32);
            append_block_case_fold(ranges, upper_low, upper_high, 0x03C3, 0x03CB, -32);
            append_block_case_fold(ranges, upper_low, upper_high, 0x0400, 0x040F, 80);
            append_block_case_fold(ranges, upper_low, upper_high, 0x0450, 0x045F, -80);
            append_block_case_fold(ranges, upper_low, upper_high, 0x0410, 0x042F, 32);
            append_block_case_fold(ranges, upper_low, upper_high, 0x0430, 0x044F, -32);
        }
    }
}

append_digit_ranges :: (ranges: *[..] Codepoint_Range) {
    array_add(ranges, .{ low = #char "0", high = #char "9" });
}

append_word_ranges :: (ranges: *[..] Codepoint_Range) {
    array_add(ranges, .{ low = #char "0", high = #char "9" });
    array_add(ranges, .{ low = #char "A", high = #char "Z" });
    array_add(ranges, .{ low = #char "_", high = #char "_" });
    array_add(ranges, .{ low = #char "a", high = #char "z" });
}

append_whitespace_ranges :: (ranges: *[..] Codepoint_Range) {
    array_add(ranges, .{ low = 0x0009, high = 0x000D });
    array_add(ranges, .{ low = 0x0020, high = 0x0020 });
    array_add(ranges, .{ low = 0x00A0, high = 0x00A0 });
    array_add(ranges, .{ low = 0x1680, high = 0x1680 });
    array_add(ranges, .{ low = 0x2000, high = 0x200A });
    array_add(ranges, .{ low = 0x2028, high = 0x2029 });
    array_add(ranges, .{ low = 0x202F, high = 0x202F });
    array_add(ranges, .{ low = 0x205F, high = 0x205F });
    array_add(ranges, .{ low = 0x3000, high = 0x3000 });
    array_add(ranges, .{ low = 0xFEFF, high = 0xFEFF });
}

append_line_terminator_ranges :: (ranges: *[..] Codepoint_Range) {
    array_add(ranges, .{ low = 0x000A, high = 0x000A });
    array_add(ranges, .{ low = 0x000D, high = 0x000D });
    array_add(ranges, .{ low = 0x2028, high = 0x2029 });
}

append_unicode_property_ranges :: (ranges: *[..] Codepoint_Range, property_name: string, property_value: string, negated: bool, allocator: Allocator) -> bool {
    local_ranges: [..] Codepoint_Range;
    local_ranges.allocator = temp;

    target_name := ifx property_value.count > 0 then property_value else property_name;
    is_script := property_name == "Script" || property_name == "sc" || property_name == "Script_Extensions" || property_name == "scx";
    is_category := property_name == "General_Category" || property_name == "gc";

    matched := false;
    if !is_script && !is_category && property_value.count == 0 {
        if target_name == "ASCII" {
            array_add(*local_ranges, .{ low = 0x0000, high = 0x007F });
            matched = true;
        } else if target_name == "ASCII_Hex_Digit" || target_name == "AHex" {
            array_add(*local_ranges, .{ low = #char "0", high = #char "9" });
            array_add(*local_ranges, .{ low = #char "A", high = #char "F" });
            array_add(*local_ranges, .{ low = #char "a", high = #char "f" });
            matched = true;
        } else if target_name == "White_Space" || target_name == "WSpace" || target_name == "space" {
            append_whitespace_ranges(*local_ranges);
            array_add(*local_ranges, .{ low = 0x0085, high = 0x0085 });
            matched = true;
        } else if target_name == "Alphabetic" || target_name == "Alpha" {
            append_letter_ranges(*local_ranges);
            matched = true;
        } else if target_name == "Lowercase" || target_name == "Lower" {
            append_lowercase_ranges(*local_ranges);
            matched = true;
        } else if target_name == "Uppercase" || target_name == "Upper" {
            append_uppercase_ranges(*local_ranges);
            matched = true;
        } else if target_name == "ID_Start" || target_name == "IDS" {
            append_letter_ranges(*local_ranges);
            matched = true;
        } else if target_name == "ID_Continue" || target_name == "IDC" {
            append_letter_ranges(*local_ranges);
            append_decimal_number_ranges(*local_ranges);
            array_add(*local_ranges, .{ low = #char "_", high = #char "_" });
            matched = true;
        } else if target_name == "Any" {
            array_add(*local_ranges, .{ low = 0x0000, high = MAXIMUM_UNICODE_CODEPOINT });
            matched = true;
        }
    }

    if !matched && !is_script {
        if target_name == "L" || target_name == "Letter" {
            append_letter_ranges(*local_ranges);
            matched = true;
        } else if target_name == "Lu" || target_name == "Uppercase_Letter" {
            append_uppercase_ranges(*local_ranges);
            matched = true;
        } else if target_name == "Ll" || target_name == "Lowercase_Letter" {
            append_lowercase_ranges(*local_ranges);
            matched = true;
        } else if target_name == "Nd" || target_name == "Decimal_Number" || target_name == "digit" {
            append_decimal_number_ranges(*local_ranges);
            matched = true;
        } else if target_name == "N" || target_name == "Number" {
            append_decimal_number_ranges(*local_ranges);
            array_add(*local_ranges, .{ low = 0x00B2, high = 0x00B3 });
            array_add(*local_ranges, .{ low = 0x00B9, high = 0x00B9 });
            array_add(*local_ranges, .{ low = 0x00BC, high = 0x00BE });
            array_add(*local_ranges, .{ low = 0x2150, high = 0x218B });
            matched = true;
        } else if target_name == "P" || target_name == "Punctuation" {
            append_punctuation_ranges(*local_ranges);
            matched = true;
        } else if target_name == "S" || target_name == "Symbol" {
            append_symbol_ranges(*local_ranges);
            matched = true;
        } else if target_name == "Z" || target_name == "Separator" {
            append_separator_ranges(*local_ranges);
            matched = true;
        } else if target_name == "Zs" || target_name == "Space_Separator" {
            array_add(*local_ranges, .{ low = 0x0020, high = 0x0020 });
            array_add(*local_ranges, .{ low = 0x00A0, high = 0x00A0 });
            array_add(*local_ranges, .{ low = 0x1680, high = 0x1680 });
            array_add(*local_ranges, .{ low = 0x2000, high = 0x200A });
            array_add(*local_ranges, .{ low = 0x202F, high = 0x202F });
            array_add(*local_ranges, .{ low = 0x205F, high = 0x205F });
            array_add(*local_ranges, .{ low = 0x3000, high = 0x3000 });
            matched = true;
        } else if target_name == "C" || target_name == "Other" {
            array_add(*local_ranges, .{ low = 0x0000, high = 0x001F });
            array_add(*local_ranges, .{ low = 0x007F, high = 0x009F });
            array_add(*local_ranges, .{ low = 0xD800, high = 0xDFFF });
            array_add(*local_ranges, .{ low = 0xE000, high = 0xF8FF });
            matched = true;
        } else if target_name == "Cc" || target_name == "Control" || target_name == "cntrl" {
            array_add(*local_ranges, .{ low = 0x0000, high = 0x001F });
            array_add(*local_ranges, .{ low = 0x007F, high = 0x009F });
            matched = true;
        }
    }

    if !matched && is_script {
        if target_name == "Latin" || target_name == "Latn" {
            array_add(*local_ranges, .{ low = 0x0041, high = 0x005A });
            array_add(*local_ranges, .{ low = 0x0061, high = 0x007A });
            array_add(*local_ranges, .{ low = 0x00C0, high = 0x00D6 });
            array_add(*local_ranges, .{ low = 0x00D8, high = 0x00F6 });
            array_add(*local_ranges, .{ low = 0x00F8, high = 0x024F });
            array_add(*local_ranges, .{ low = 0x1E00, high = 0x1EFF });
            matched = true;
        } else if target_name == "Greek" || target_name == "Grek" {
            array_add(*local_ranges, .{ low = 0x0370, high = 0x03FF });
            array_add(*local_ranges, .{ low = 0x1F00, high = 0x1FFF });
            matched = true;
        } else if target_name == "Cyrillic" || target_name == "Cyrl" {
            array_add(*local_ranges, .{ low = 0x0400, high = 0x052F });
            matched = true;
        } else if target_name == "Common" || target_name == "Zyyy" {
            array_add(*local_ranges, .{ low = 0x0000, high = 0x0040 });
            array_add(*local_ranges, .{ low = 0x005B, high = 0x0060 });
            array_add(*local_ranges, .{ low = 0x007B, high = 0x00BF });
            array_add(*local_ranges, .{ low = 0x2000, high = 0x206F });
            matched = true;
        }
    }

    if !matched return false;

    normalize_codepoint_ranges(*local_ranges);
    if negated {
        inverted := negate_codepoint_ranges(local_ranges, MAXIMUM_UNICODE_CODEPOINT, temp);
        for inverted array_add(ranges, it);
    } else {
        for local_ranges array_add(ranges, it);
    }

    return true;
}

normalize_codepoint_ranges :: (ranges: *[..] Codepoint_Range) {
    if ranges.count <= 1 return;

    quick_sort(ranges.*, (left: Codepoint_Range, right: Codepoint_Range) -> int {
        if left.low < right.low return -1;
        if left.low > right.low return 1;
        if left.high < right.high return -1;
        if left.high > right.high return 1;
        return 0;
    });

    write_index := 0;
    for read_index: 1..ranges.count-1 {
        current := ranges.data[read_index];
        previous := *ranges.data[write_index];
        if current.low <= previous.high || (previous.high < 0xFFFFFFFF && current.low == previous.high + 1) {
            if current.high > previous.high previous.high = current.high;
        } else {
            write_index += 1;
            ranges.data[write_index] = current;
        }
    }

    ranges.count = write_index + 1;
}

negate_codepoint_ranges :: (ranges: [] Codepoint_Range, maximum_codepoint: u32, allocator: Allocator) -> [..] Codepoint_Range {
    result: [..] Codepoint_Range;
    result.allocator = allocator;

    cursor: u32 = 0;
    for ranges {
        if it.low > maximum_codepoint break;
        if cursor < it.low {
            array_add(*result, .{ low = cursor, high = it.low - 1 });
        }
        if it.high >= maximum_codepoint {
            return result;
        }
        cursor = it.high + 1;
    }

    if cursor <= maximum_codepoint {
        array_add(*result, .{ low = cursor, high = maximum_codepoint });
    }

    return result;
}

intersect_codepoint_ranges :: (left: [] Codepoint_Range, right: [] Codepoint_Range, allocator: Allocator) -> [..] Codepoint_Range {
    result: [..] Codepoint_Range;
    result.allocator = allocator;

    left_index := 0;
    right_index := 0;
    while left_index < left.count && right_index < right.count {
        low := max(left[left_index].low, right[right_index].low);
        high := min(left[left_index].high, right[right_index].high);
        if low <= high {
            array_add(*result, .{ low = low, high = high });
        }
        if left[left_index].high < right[right_index].high {
            left_index += 1;
        } else {
            right_index += 1;
        }
    }

    return result;
}

subtract_codepoint_ranges :: (left: [] Codepoint_Range, right: [] Codepoint_Range, allocator: Allocator) -> [..] Codepoint_Range {
    inverted := negate_codepoint_ranges(right, MAXIMUM_UNICODE_CODEPOINT, temp);
    return intersect_codepoint_ranges(left, inverted, allocator);
}

codepoint_in_ranges :: (ranges: [] Codepoint_Range, codepoint: u32) -> bool #no_abc {
    low := 0;
    high := ranges.count - 1;
    while low <= high {
        middle := (low + high) >> 1;
        entry := ranges.data[middle];
        if codepoint < entry.low {
            high = middle - 1;
        } else if codepoint > entry.high {
            low = middle + 1;
        } else {
            return true;
        }
    }
    return false;
}

Codepoint_Range :: struct {
    low:  u32;
    high: u32;
}

MAXIMUM_UNICODE_CODEPOINT :: 0x10FFFF;

#scope_file

append_single_folded_codepoint :: (ranges: *[..] Codepoint_Range, codepoint: u32, unicode_mode: bool) {
    array_add(ranges, .{ low = codepoint, high = codepoint });

    if codepoint >= #char "A" && codepoint <= #char "Z" {
        array_add(ranges, .{ low = codepoint + 32, high = codepoint + 32 });
        return;
    }
    if codepoint >= #char "a" && codepoint <= #char "z" {
        array_add(ranges, .{ low = codepoint - 32, high = codepoint - 32 });
        if unicode_mode && codepoint == #char "s" {
            array_add(ranges, .{ low = 0x017F, high = 0x017F });
        } else if unicode_mode && codepoint == #char "k" {
            array_add(ranges, .{ low = 0x212A, high = 0x212A });
        }
        return;
    }
    if unicode_mode {
        if codepoint == 0x017F {
            array_add(ranges, .{ low = #char "s", high = #char "s" });
            array_add(ranges, .{ low = #char "S", high = #char "S" });
            return;
        }
        if codepoint == 0x212A {
            array_add(ranges, .{ low = #char "k", high = #char "k" });
            array_add(ranges, .{ low = #char "K", high = #char "K" });
            return;
        }
        if codepoint == 0x03C2 || codepoint == 0x03C3 || codepoint == 0x03A3 {
            array_add(ranges, .{ low = 0x03A3, high = 0x03A3 });
            array_add(ranges, .{ low = 0x03C2, high = 0x03C3 });
            return;
        }
        if codepoint == 0x0345 || codepoint == 0x0399 || codepoint == 0x03B9 {
            array_add(ranges, .{ low = 0x0345, high = 0x0345 });
            array_add(ranges, .{ low = 0x0399, high = 0x0399 });
            array_add(ranges, .{ low = 0x03B9, high = 0x03B9 });
            return;
        }
    }

    if codepoint == 0x00FF { array_add(ranges, .{ low = 0x0178, high = 0x0178 }); return; }
    if codepoint == 0x0178 { array_add(ranges, .{ low = 0x00FF, high = 0x00FF }); return; }

    if codepoint >= 0x00C0 && codepoint <= 0x00D6 { array_add(ranges, .{ low = codepoint + 32, high = codepoint + 32 }); return; }
    if codepoint >= 0x00E0 && codepoint <= 0x00F6 { array_add(ranges, .{ low = codepoint - 32, high = codepoint - 32 }); return; }
    if codepoint >= 0x00D8 && codepoint <= 0x00DE { array_add(ranges, .{ low = codepoint + 32, high = codepoint + 32 }); return; }
    if codepoint >= 0x00F8 && codepoint <= 0x00FE { array_add(ranges, .{ low = codepoint - 32, high = codepoint - 32 }); return; }
    if codepoint >= 0x0100 && codepoint <= 0x012F {
        pair := ifx (codepoint & 1) == 0 then codepoint + 1 else codepoint - 1;
        array_add(ranges, .{ low = pair, high = pair });
        return;
    }
    if codepoint >= 0x0132 && codepoint <= 0x0137 {
        pair := ifx (codepoint & 1) == 0 then codepoint + 1 else codepoint - 1;
        array_add(ranges, .{ low = pair, high = pair });
        return;
    }
    if codepoint >= 0x0139 && codepoint <= 0x0148 {
        pair := ifx (codepoint & 1) == 1 then codepoint + 1 else codepoint - 1;
        array_add(ranges, .{ low = pair, high = pair });
        return;
    }
    if codepoint >= 0x014A && codepoint <= 0x0177 {
        pair := ifx (codepoint & 1) == 0 then codepoint + 1 else codepoint - 1;
        array_add(ranges, .{ low = pair, high = pair });
        return;
    }
    if codepoint >= 0x0179 && codepoint <= 0x017E {
        pair := ifx (codepoint & 1) == 1 then codepoint + 1 else codepoint - 1;
        array_add(ranges, .{ low = pair, high = pair });
        return;
    }
    if codepoint >= 0x0391 && codepoint <= 0x03A1 { array_add(ranges, .{ low = codepoint + 32, high = codepoint + 32 }); return; }
    if codepoint >= 0x03B1 && codepoint <= 0x03C1 { array_add(ranges, .{ low = codepoint - 32, high = codepoint - 32 }); return; }
    if codepoint >= 0x03A3 && codepoint <= 0x03AB { array_add(ranges, .{ low = codepoint + 32, high = codepoint + 32 }); return; }
    if codepoint >= 0x03C3 && codepoint <= 0x03CB { array_add(ranges, .{ low = codepoint - 32, high = codepoint - 32 }); return; }
    if codepoint >= 0x0400 && codepoint <= 0x040F { array_add(ranges, .{ low = codepoint + 80, high = codepoint + 80 }); return; }
    if codepoint >= 0x0450 && codepoint <= 0x045F { array_add(ranges, .{ low = codepoint - 80, high = codepoint - 80 }); return; }
    if codepoint >= 0x0410 && codepoint <= 0x042F { array_add(ranges, .{ low = codepoint + 32, high = codepoint + 32 }); return; }
    if codepoint >= 0x0430 && codepoint <= 0x044F { array_add(ranges, .{ low = codepoint - 32, high = codepoint - 32 }); return; }
}

append_block_case_fold :: (ranges: *[..] Codepoint_Range, low: u32, high: u32, block_low: u32, block_high: u32, delta: s32) {
    if low > block_high || high < block_low return;
    overlap_low := cast(s32) max(low, block_low);
    overlap_high := cast(s32) min(high, block_high);
    array_add(ranges, .{ low = cast(u32) (overlap_low + delta), high = cast(u32) (overlap_high + delta) });
}

append_uppercase_ranges :: (ranges: *[..] Codepoint_Range) {
    array_add(ranges, .{ low = #char "A", high = #char "Z" });
    array_add(ranges, .{ low = 0x00C0, high = 0x00D6 });
    array_add(ranges, .{ low = 0x00D8, high = 0x00DE });
    array_add(ranges, .{ low = 0x0391, high = 0x03A1 });
    array_add(ranges, .{ low = 0x03A3, high = 0x03AB });
    array_add(ranges, .{ low = 0x0400, high = 0x042F });
}

append_lowercase_ranges :: (ranges: *[..] Codepoint_Range) {
    array_add(ranges, .{ low = #char "a", high = #char "z" });
    array_add(ranges, .{ low = 0x00DF, high = 0x00F6 });
    array_add(ranges, .{ low = 0x00F8, high = 0x00FF });
    array_add(ranges, .{ low = 0x03B1, high = 0x03C9 });
    array_add(ranges, .{ low = 0x0430, high = 0x045F });
}

append_letter_ranges :: (ranges: *[..] Codepoint_Range) {
    append_uppercase_ranges(ranges);
    append_lowercase_ranges(ranges);
    array_add(ranges, .{ low = 0x0100, high = 0x024F });
    array_add(ranges, .{ low = 0x0370, high = 0x0373 });
    array_add(ranges, .{ low = 0x0376, high = 0x0377 });
    array_add(ranges, .{ low = 0x037B, high = 0x037D });
    array_add(ranges, .{ low = 0x0386, high = 0x0386 });
    array_add(ranges, .{ low = 0x0388, high = 0x038A });
    array_add(ranges, .{ low = 0x038C, high = 0x038C });
    array_add(ranges, .{ low = 0x038E, high = 0x0390 });
    array_add(ranges, .{ low = 0x03CA, high = 0x03F5 });
    array_add(ranges, .{ low = 0x0460, high = 0x052F });
    array_add(ranges, .{ low = 0x0531, high = 0x0587 });
    array_add(ranges, .{ low = 0x05D0, high = 0x05EA });
    array_add(ranges, .{ low = 0x0620, high = 0x064A });
    array_add(ranges, .{ low = 0x1E00, high = 0x1EFF });
    array_add(ranges, .{ low = 0x3040, high = 0x309F });
    array_add(ranges, .{ low = 0x30A0, high = 0x30FF });
    array_add(ranges, .{ low = 0x4E00, high = 0x9FFF });
    array_add(ranges, .{ low = 0xAC00, high = 0xD7AF });
}

append_decimal_number_ranges :: (ranges: *[..] Codepoint_Range) {
    array_add(ranges, .{ low = #char "0", high = #char "9" });
    array_add(ranges, .{ low = 0x0660, high = 0x0669 });
    array_add(ranges, .{ low = 0x06F0, high = 0x06F9 });
    array_add(ranges, .{ low = 0x0966, high = 0x096F });
    array_add(ranges, .{ low = 0xFF10, high = 0xFF19 });
}

append_punctuation_ranges :: (ranges: *[..] Codepoint_Range) {
    array_add(ranges, .{ low = 0x0021, high = 0x0023 });
    array_add(ranges, .{ low = 0x0025, high = 0x002A });
    array_add(ranges, .{ low = 0x002C, high = 0x002F });
    array_add(ranges, .{ low = 0x003A, high = 0x003B });
    array_add(ranges, .{ low = 0x003F, high = 0x0040 });
    array_add(ranges, .{ low = 0x005B, high = 0x005D });
    array_add(ranges, .{ low = 0x005F, high = 0x005F });
    array_add(ranges, .{ low = 0x007B, high = 0x007B });
    array_add(ranges, .{ low = 0x007D, high = 0x007D });
    array_add(ranges, .{ low = 0x00A1, high = 0x00A1 });
    array_add(ranges, .{ low = 0x00AB, high = 0x00AB });
    array_add(ranges, .{ low = 0x00B7, high = 0x00B7 });
    array_add(ranges, .{ low = 0x00BB, high = 0x00BB });
    array_add(ranges, .{ low = 0x00BF, high = 0x00BF });
    array_add(ranges, .{ low = 0x2010, high = 0x2027 });
    array_add(ranges, .{ low = 0x2030, high = 0x205E });
}

append_symbol_ranges :: (ranges: *[..] Codepoint_Range) {
    array_add(ranges, .{ low = 0x0024, high = 0x0024 });
    array_add(ranges, .{ low = 0x002B, high = 0x002B });
    array_add(ranges, .{ low = 0x003C, high = 0x003E });
    array_add(ranges, .{ low = 0x005E, high = 0x005E });
    array_add(ranges, .{ low = 0x0060, high = 0x0060 });
    array_add(ranges, .{ low = 0x007C, high = 0x007C });
    array_add(ranges, .{ low = 0x007E, high = 0x007E });
    array_add(ranges, .{ low = 0x00A2, high = 0x00A9 });
    array_add(ranges, .{ low = 0x00AC, high = 0x00AC });
    array_add(ranges, .{ low = 0x00AE, high = 0x00B1 });
    array_add(ranges, .{ low = 0x00B4, high = 0x00B4 });
    array_add(ranges, .{ low = 0x00B6, high = 0x00B6 });
    array_add(ranges, .{ low = 0x00B8, high = 0x00B8 });
    array_add(ranges, .{ low = 0x00D7, high = 0x00D7 });
    array_add(ranges, .{ low = 0x00F7, high = 0x00F7 });
    array_add(ranges, .{ low = 0x20A0, high = 0x20CF });
    array_add(ranges, .{ low = 0x2190, high = 0x23FF });
    array_add(ranges, .{ low = 0x2600, high = 0x27BF });
    array_add(ranges, .{ low = 0x1F300, high = 0x1FAFF });
}

append_separator_ranges :: (ranges: *[..] Codepoint_Range) {
    array_add(ranges, .{ low = 0x0020, high = 0x0020 });
    array_add(ranges, .{ low = 0x00A0, high = 0x00A0 });
    array_add(ranges, .{ low = 0x1680, high = 0x1680 });
    array_add(ranges, .{ low = 0x2000, high = 0x200A });
    array_add(ranges, .{ low = 0x2028, high = 0x2029 });
    array_add(ranges, .{ low = 0x202F, high = 0x202F });
    array_add(ranges, .{ low = 0x205F, high = 0x205F });
    array_add(ranges, .{ low = 0x3000, high = 0x3000 });
}
