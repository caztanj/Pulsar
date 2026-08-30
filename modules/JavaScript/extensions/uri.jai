#scope_module

init_vm_uri :: (vm: *Vm) {
    init_global_uri_function(vm, "decodeURI",          uri_decode_uri);
    init_global_uri_function(vm, "decodeURIComponent", uri_decode_uri_component);
    init_global_uri_function(vm, "encodeURI",          uri_encode_uri);
    init_global_uri_function(vm, "encodeURIComponent", uri_encode_uri_component);
}

#scope_file

init_global_uri_function :: (vm: *Vm, name: string, function: Native_Function) {
    object, prototype := add_global_object(vm, name, function, length = 1.0, has_prototype = false);
    if !object return;
    object.is_not_constructor = true;
}

is_reserved_uri_character :: (character: u8) -> bool #expand {
    return character == #char ";" || character == #char "/" || character == #char "?" || character == #char ":" || character == #char "@" || character == #char "&" || character == #char "=" || character == #char "+" || character == #char "$" || character == #char "," || character == #char "#";
}

uri_decode_uri :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if is_new {
        throw_exception(vm, "TypeError: decodeURI is not a constructor");
        return .{};
    }
    return decode_uri_common(vm, arguments, false);
}

uri_decode_uri_component :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if is_new {
        throw_exception(vm, "TypeError: decodeURIComponent is not a constructor");
        return .{};
    }
    return decode_uri_common(vm, arguments, true);
}

uri_encode_uri :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if is_new {
        throw_exception(vm, "TypeError: encodeURI is not a constructor");
        return .{};
    }
    return encode_uri_common(vm, arguments, false);
}

uri_encode_uri_component :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if is_new {
        throw_exception(vm, "TypeError: encodeURIComponent is not a constructor");
        return .{};
    }
    return encode_uri_common(vm, arguments, true);
}

append_utf8_code_point :: (builder: *String_Builder, code_point: u32) {
    if code_point < 0x80 {
        append(builder, cast(u8) code_point);
    } else if code_point < 0x800 {
        append(builder, cast(u8) (0xC0 | (code_point >> 6)));
        append(builder, cast(u8) (0x80 | (code_point & 0x3F)));
    } else if code_point < 0x10000 {
        append(builder, cast(u8) (0xE0 | (code_point >> 12)));
        append(builder, cast(u8) (0x80 | ((code_point >> 6) & 0x3F)));
        append(builder, cast(u8) (0x80 | (code_point & 0x3F)));
    } else if code_point <= 0x10FFFF {
        append(builder, cast(u8) (0xF0 | (code_point >> 18)));
        append(builder, cast(u8) (0x80 | ((code_point >> 12) & 0x3F)));
        append(builder, cast(u8) (0x80 | ((code_point >> 6) & 0x3F)));
        append(builder, cast(u8) (0x80 | (code_point & 0x3F)));
    }
}

hex_digit_value :: (character: u8) -> int #expand {
    if character >= #char "0" && character <= #char "9" return character - #char "0";
    if character >= #char "A" && character <= #char "F" return character - #char "A" + 10;
    if character >= #char "a" && character <= #char "f" return character - #char "a" + 10;
    return -1;
}

to_hex_digit :: (value: int) -> u8 #expand {
    if value >= 0 && value <= 9 return cast(u8) (#char "0" + value);
    if value >= 10 && value <= 15 return cast(u8) (#char "A" + (value - 10));
    return #char "0";
}

decode_uri_common :: (vm: *Vm, arguments: [] Value, is_component: bool) -> Value {
    if arguments.count == 0 return .{ type = .STRING, s = "undefined" };

    uri_string := abstract_to_string(vm, arguments[0]);
    if vm.has_exception return .{};

    has_percent := false;
    for 0..uri_string.count-1 {
        if uri_string[it] == #char "%" {
            has_percent = true;
            break;
        }
    }
    if !has_percent return .{ type = .STRING, s = uri_string };

    builder: String_Builder;
    index := 0;
    string_length := uri_string.count;

    while index < string_length {
        character := uri_string[index];
        if character != #char "%" {
            append(*builder, character);
            index += 1;
            continue;
        }

        if index + 2 >= string_length {
            throw_exception(vm, "URIError: URI malformed");
            free_buffers(*builder);
            return .{};
        }

        hex_digit_1 := hex_digit_value(uri_string[index+1]);
        hex_digit_2 := hex_digit_value(uri_string[index+2]);
        if hex_digit_1 < 0 || hex_digit_2 < 0 {
            throw_exception(vm, "URIError: URI malformed");
            free_buffers(*builder);
            return .{};
        }

        byte_1 := (hex_digit_1 << 4) | hex_digit_2;
        index += 3;

        if (byte_1 & 0x80) == 0 {
            character_byte := cast(u8) byte_1;
            if !is_component && is_reserved_uri_character(character_byte) {
                append(*builder, uri_string[index-3]);
                append(*builder, uri_string[index-2]);
                append(*builder, uri_string[index-1]);
            } else {
                append(*builder, character_byte);
            }
        } else {
            needed: int;
            min_value: u32;
            if (byte_1 & 0xE0) == 0xC0 {
                needed = 2;
                min_value = 0x80;
            } else if (byte_1 & 0xF0) == 0xE0 {
                needed = 3;
                min_value = 0x800;
            } else if (byte_1 & 0xF8) == 0xF0 {
                needed = 4;
                min_value = 0x10000;
            } else {
                throw_exception(vm, "URIError: URI malformed");
                free_buffers(*builder);
                return .{};
            }

            bytes: [4] u8;
            bytes[0] = cast(u8) byte_1;

            for byte_offset_index: 1..needed-1 {
                if index + 2 >= string_length || uri_string[index] != #char "%" {
                    throw_exception(vm, "URIError: URI malformed");
                    free_buffers(*builder);
                    return .{};
                }
                current_hex_1 := hex_digit_value(uri_string[index+1]);
                current_hex_2 := hex_digit_value(uri_string[index+2]);
                if current_hex_1 < 0 || current_hex_2 < 0 {
                    throw_exception(vm, "URIError: URI malformed");
                    free_buffers(*builder);
                    return .{};
                }
                current_byte := (current_hex_1 << 4) | current_hex_2;
                if (current_byte & 0xC0) != 0x80 {
                    throw_exception(vm, "URIError: URI malformed");
                    free_buffers(*builder);
                    return .{};
                }
                if byte_offset_index == 1 {
                    if byte_1 == 0xF0 && current_byte < 0x90 {
                        throw_exception(vm, "URIError: URI malformed");
                        free_buffers(*builder);
                        return .{};
                    }
                    if byte_1 == 0xF4 && current_byte > 0x8F {
                        throw_exception(vm, "URIError: URI malformed");
                        free_buffers(*builder);
                        return .{};
                    }
                }
                bytes[byte_offset_index] = cast(u8) current_byte;
                index += 3;
            }

            code_point: u32 = 0;
            if needed == 2 {
                code_point = ((cast(u32) bytes[0] & 0x1F) << 6) | (cast(u32) bytes[1] & 0x3F);
            } else if needed == 3 {
                code_point = ((cast(u32) bytes[0] & 0x0F) << 12) | ((cast(u32) bytes[1] & 0x3F) << 6) | (cast(u32) bytes[2] & 0x3F);
            } else if needed == 4 {
                code_point = ((cast(u32) bytes[0] & 0x07) << 18) | ((cast(u32) bytes[1] & 0x3F) << 12) | ((cast(u32) bytes[2] & 0x3F) << 6) | (cast(u32) bytes[3] & 0x3F);
            }

            if code_point < min_value || code_point > 0x10FFFF || (code_point >= 0xD800 && code_point <= 0xDFFF) {
                throw_exception(vm, "URIError: URI malformed");
                free_buffers(*builder);
                return .{};
            }

            if code_point < 0x10000 {
                append_utf8_code_point(*builder, code_point);
            } else {
                surrogate_value := code_point - 0x10000;
                high_surrogate := 0xD800 + (surrogate_value >> 10);
                low_surrogate := 0xDC00 + (surrogate_value & 0x03FF);
                append_utf8_code_point(*builder, high_surrogate);
                append_utf8_code_point(*builder, low_surrogate);
            }
        }
    }

    result_string := allocate_string_from_builder(vm, *builder);
    free_buffers(*builder);
    return .{ type = .STRING, s = result_string };
}

is_uri_unescaped :: (character: u8, is_component: bool) -> bool {
    if (character >= #char "A" && character <= #char "Z") || (character >= #char "a" && character <= #char "z") || (character >= #char "0" && character <= #char "9") return true;
    if character == #char "-" || character == #char "_" || character == #char "." || character == #char "!" || character == #char "~" || character == #char "*" || character == #char "'" || character == #char "(" || character == #char ")" return true;
    if !is_component {
        if character == #char ";" || character == #char "/" || character == #char "?" || character == #char ":" || character == #char "@" || character == #char "&" || character == #char "=" || character == #char "+" || character == #char "$" || character == #char "," || character == #char "#" return true;
    }
    return false;
}

encode_uri_common :: (vm: *Vm, arguments: [] Value, is_component: bool) -> Value {
    if arguments.count == 0 return .{ type = .STRING, s = "undefined" };

    uri_string := abstract_to_string(vm, arguments[0]);
    if vm.has_exception return .{};

    builder: String_Builder;
    index := 0;
    string_length := uri_string.count;

    while index < string_length {
        character := uri_string[index];
        if (character & 0x80) == 0 {
            if is_uri_unescaped(character, is_component) {
                append(*builder, character);
            } else {
                append(*builder, #char "%");
                append(*builder, to_hex_digit((character >> 4) & 0xF));
                append(*builder, to_hex_digit(character & 0xF));
            }
            index += 1;
        } else {
            needed := 0;
            if (character & 0xE0) == 0xC0 needed = 2;
            else if (character & 0xF0) == 0xE0 needed = 3;
            else if (character & 0xF8) == 0xF0 needed = 4;

            if needed == 0 || index + needed > string_length {
                throw_exception(vm, "URIError: URI malformed");
                free_buffers(*builder);
                return .{};
            }

            for byte_offset_index: 1..needed-1 {
                if (uri_string[index + byte_offset_index] & 0xC0) != 0x80 {
                    throw_exception(vm, "URIError: URI malformed");
                    free_buffers(*builder);
                    return .{};
                }
            }

            if needed == 2 {
                code_point := ((cast(u32)(uri_string[index] & 0x1F)) << 6) | (cast(u32)(uri_string[index + 1] & 0x3F));
                if code_point < 0x80 {
                    throw_exception(vm, "URIError: URI malformed");
                    free_buffers(*builder);
                    return .{};
                }
            } else if needed == 3 {
                byte_1 := cast(u32) uri_string[index];
                byte_2 := cast(u32) uri_string[index + 1];
                byte_3 := cast(u32) uri_string[index + 2];
                code_point := ((byte_1 & 0x0F) << 12) | ((byte_2 & 0x3F) << 6) | (byte_3 & 0x3F);

                if code_point < 0x800 {
                    throw_exception(vm, "URIError: URI malformed");
                    free_buffers(*builder);
                    return .{};
                }

                if code_point >= 0xD800 && code_point <= 0xDBFF {
                    if index + 6 > string_length {
                        throw_exception(vm, "URIError: URI malformed");
                        free_buffers(*builder);
                        return .{};
                    }
                    next_byte_1 := cast(u32) uri_string[index + 3];
                    next_byte_2 := cast(u32) uri_string[index + 4];
                    next_byte_3 := cast(u32) uri_string[index + 5];
                    if (next_byte_1 & 0xF0) != 0xE0 || (next_byte_2 & 0xC0) != 0x80 || (next_byte_3 & 0xC0) != 0x80 {
                        throw_exception(vm, "URIError: URI malformed");
                        free_buffers(*builder);
                        return .{};
                    }
                    code_point_2 := ((next_byte_1 & 0x0F) << 12) | ((next_byte_2 & 0x3F) << 6) | (next_byte_3 & 0x3F);
                    if code_point_2 < 0xDC00 || code_point_2 > 0xDFFF {
                        throw_exception(vm, "URIError: URI malformed");
                        free_buffers(*builder);
                        return .{};
                    }

                    combined_value := (code_point - 0xD800) * 0x400 + (code_point_2 - 0xDC00) + 0x10000;
                    utf8_byte_1 := cast(u8) (0xF0 | (combined_value >> 18));
                    utf8_byte_2 := cast(u8) (0x80 | ((combined_value >> 12) & 0x3F));
                    utf8_byte_3 := cast(u8) (0x80 | ((combined_value >> 6) & 0x3F));
                    utf8_byte_4 := cast(u8) (0x80 | (combined_value & 0x3F));

                    append(*builder, #char "%");
                    append(*builder, to_hex_digit((utf8_byte_1 >> 4) & 0xF));
                    append(*builder, to_hex_digit(utf8_byte_1 & 0xF));
                    append(*builder, #char "%");
                    append(*builder, to_hex_digit((utf8_byte_2 >> 4) & 0xF));
                    append(*builder, to_hex_digit(utf8_byte_2 & 0xF));
                    append(*builder, #char "%");
                    append(*builder, to_hex_digit((utf8_byte_3 >> 4) & 0xF));
                    append(*builder, to_hex_digit(utf8_byte_3 & 0xF));
                    append(*builder, #char "%");
                    append(*builder, to_hex_digit((utf8_byte_4 >> 4) & 0xF));
                    append(*builder, to_hex_digit(utf8_byte_4 & 0xF));

                    index += 6;
                    continue;
                } else if code_point >= 0xDC00 && code_point <= 0xDFFF {
                    throw_exception(vm, "URIError: URI malformed");
                    free_buffers(*builder);
                    return .{};
                }
            } else if needed == 4 {
                byte_1 := cast(u32) uri_string[index];
                byte_2 := cast(u32) uri_string[index + 1];
                byte_3 := cast(u32) uri_string[index + 2];
                byte_4 := cast(u32) uri_string[index + 3];
                code_point := ((byte_1 & 0x07) << 18) | ((byte_2 & 0x3F) << 12) | ((byte_3 & 0x3F) << 6) | (byte_4 & 0x3F);
                if code_point < 0x10000 || code_point > 0x10FFFF {
                    throw_exception(vm, "URIError: URI malformed");
                    free_buffers(*builder);
                    return .{};
                }
            }

            for byte_offset_index: 0..needed-1 {
                current_byte := uri_string[index + byte_offset_index];
                append(*builder, #char "%");
                append(*builder, to_hex_digit((current_byte >> 4) & 0xF));
                append(*builder, to_hex_digit(current_byte & 0xF));
            }
            index += needed;
        }
    }

    result_string := allocate_string_from_builder(vm, *builder);
    free_buffers(*builder);
    return .{ type = .STRING, s = result_string };
}
