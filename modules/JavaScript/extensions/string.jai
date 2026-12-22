#scope_module

init_vm_string :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "String", string_constructor, *vm.string_prototype, length = 1.0);
    if !object return;

    prototype.kind = .STRING_WRAPPER;
    prototype.primitive_value = .{ type = .STRING, s = "" };

    add_instance_method(vm, prototype, "indexOf",     string_index_of);
    add_instance_method(vm, prototype, "substring",   string_substring);
    add_instance_method(vm, prototype, "toLowerCase", string_to_lower_case);
    add_instance_method(vm, prototype, "toUpperCase", string_to_upper_case);
    add_instance_method(vm, prototype, "charAt",      string_char_at);
    add_instance_method(vm, prototype, "includes",    string_includes);
    add_instance_method(vm, prototype, "repeat",      string_repeat);
    add_instance_method(vm, prototype, "trim",        string_trim);
    add_instance_method(vm, prototype, "split",       string_split);
    add_instance_method(vm, prototype, "startsWith",  string_starts_with);
    add_instance_method(vm, prototype, "endsWith",    string_ends_with);
    add_instance_method(vm, prototype, "slice",       string_slice);
    add_instance_method(vm, prototype, "replace",     string_replace);
    add_instance_method(vm, prototype, "padStart",    string_pad_start);
    add_instance_method(vm, prototype, "padEnd",      string_pad_end);
    add_instance_method(vm, prototype, "trimStart",   string_trim_start);
    add_instance_method(vm, prototype, "trimEnd",     string_trim_end);
    add_instance_method(vm, prototype, "charCodeAt",   string_char_code_at);
    add_instance_method(vm, prototype, "at",          string_at);
    add_instance_method(vm, prototype, "concat",      string_concat);
    add_instance_method(vm, prototype, "toString",    string_to_string);
    add_instance_method(vm, prototype, "valueOf",     string_value_of);

    add_static_method(vm, object, "fromCharCode",  string_from_char_code);
    add_static_method(vm, object, "fromCodePoint", string_from_code_point);
}

#scope_file

string_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    string_value := "";

    if arguments.count > 0 {
        if !is_new && arguments[0].type == .SYMBOL {
            string_value = allocate_string(vm, value_to_string(vm, arguments[0]));
        } else {
            string_value = abstract_to_string(vm, arguments[0]);
            if vm.has_exception return .{};
        }
    }

    if is_new {
        string_object := allocate_object(vm);

        string_object.kind            = .STRING_WRAPPER;
        string_object.primitive_value = .{ type = .STRING, s = string_value };
        string_object.prototype       = vm.string_prototype;

        return .{ type = .OBJECT, object = string_object };
    }

    return .{ type = .STRING, s = string_value };
}

string_index_of :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .STRING return .{ type = .NUMBER, number = -1.0 };
    if arguments.count == 0 return .{ type = .NUMBER, number = -1.0 };

    search_string := value_to_string(vm, arguments[0]);
    start_index   := 0;

    if arguments.count > 1 start_index = cast(int) value_to_number(arguments[1]);

    if start_index < 0 start_index = 0;

    if start_index >= this.s.count {
        if search_string == "" return .{ type = .NUMBER, number = cast(float64) this.s.count };
        return .{ type = .NUMBER, number = -1.0 };
    }

    substring := slice(this.s, start_index, this.s.count - start_index);
    index     := find_index_from_left(substring, search_string);

    if index == -1 return .{ type = .NUMBER, number = -1.0 };

    return .{ type = .NUMBER, number = cast(float64) (index + start_index) };
}

string_substring :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .STRING return .{ type = .UNDEFINED };
    if arguments.count == 0 return this;

    start := cast(int) value_to_number(arguments[0]);
    end   := this.s.count;

    if arguments.count > 1 end = cast(int) value_to_number(arguments[1]);

    if start < 0 start = 0;
    if end < 0   end = 0;

    if start > this.s.count start = this.s.count;
    if end > this.s.count   end = this.s.count;

    if start > end {
        temp := start;

        start = end;
        end   = temp;
    }

    result           := slice(this.s, start, end - start);
    allocated_result := allocate_string(vm, result);
    return .{ type = .STRING, s = allocated_result };
}

string_to_lower_case :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .STRING return .{ type = .UNDEFINED };

    result := to_lower_copy(this.s,, temp);
    return .{ type = .STRING, s = allocate_string(vm, result) };
}

string_to_upper_case :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .STRING return .{ type = .UNDEFINED };

    result := to_upper_copy(this.s,, temp);
    return .{ type = .STRING, s = allocate_string(vm, result) };
}

string_char_at :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .STRING return .{ type = .STRING, s = "" };

    index := 0;

    if arguments.count > 0 index = cast(int) value_to_number(arguments[0]);

    if index < 0 || index >= this.s.count return .{ type = .STRING, s = "" };

    result           := slice(this.s, index, 1);
    allocated_result := allocate_string(vm, result);

    return .{ type = .STRING, s = allocated_result };
}

string_includes :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .STRING return .{ type = .BOOLEAN, boolean = false };
    if arguments.count == 0 return .{ type = .BOOLEAN, boolean = false };

    search_string := value_to_string(vm, arguments[0]);
    index         := find_index_from_left(this.s, search_string);

    return .{ type = .BOOLEAN, boolean = index != -1 };
}

string_repeat :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .STRING return .{ type = .UNDEFINED };

    count := 0;

    if arguments.count > 0 {
        count_float := value_to_number(arguments[0]);
        if isinf(count_float) || count_float < 0 {
            throw_exception(vm, "RangeError: Invalid count value");
            return .{};
        }
        if isnan(count_float) then count_float = 0;
        count = cast(int) count_float;
    }

    if count == 0 || this.s.count == 0 {
        return .{ type = .STRING, s = "" };
    }

    builder: String_Builder;
    builder.allocator = temp;

    for 1..count append(*builder, this.s);

    result := allocate_string_from_builder(vm, *builder);
    return .{ type = .STRING, s = result };
}

string_trim :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .STRING return .{ type = .UNDEFINED };

    result           := trim_ecma_whitespace(this.s);
    allocated_result := allocate_string(vm, result);

    return .{ type = .STRING, s = allocated_result };
}

string_split :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .STRING return .{ type = .UNDEFINED };

    separator := "";
    if arguments.count > 0 separator = value_to_string(vm, arguments[0]);

    object := allocate_object(vm);

    object.kind      = .ARRAY;
    object.prototype = vm.array_prototype;

    if separator == "" {
        for 0..this.s.count-1 {
            char           := slice(this.s, it, 1);
            allocated := allocate_string(vm, char);
            array_add(*object.elements,      .{ type = .STRING, s = allocated });
        }
    } else {
        parts := split(this.s, separator,, temp);

        for parts {
            allocated_part := allocate_string(vm, it);
            array_add(*object.elements,      .{ type = .STRING, s = allocated_part });
        }
    }

    return .{ type = .ARRAY, object = object };
}

string_starts_with :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .STRING return .{ type = .BOOLEAN, boolean = false };
    if arguments.count == 0 return .{ type = .BOOLEAN, boolean = false };

    search_string := value_to_string(vm, arguments[0]);
    position      := 0;

    if arguments.count > 1 position = cast(int) value_to_number(arguments[1]);

    if position < 0            position = 0;
    if position > this.s.count return .{ type = .BOOLEAN, boolean = false };

    substring := slice(this.s, position, this.s.count - position);

    return .{ type = .BOOLEAN, boolean = starts_with(substring, search_string) };
}

string_ends_with :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .STRING return .{ type = .BOOLEAN, boolean = false };
    if arguments.count == 0 return .{ type = .BOOLEAN, boolean = false };

    search_string := value_to_string(vm, arguments[0]);
    end_position  := this.s.count;

    if arguments.count > 1 end_position = cast(int) value_to_number(arguments[1]);

    if end_position < 0            end_position = 0;
    if end_position > this.s.count end_position = this.s.count;

    substring := slice(this.s, 0, end_position);

    return .{ type = .BOOLEAN, boolean = ends_with(substring, search_string) };
}

string_slice :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .STRING return .{ type = .UNDEFINED };
    if arguments.count == 0 return this;

    start := cast(int) value_to_number(arguments[0]);

    if start < 0            start = max(0, this.s.count + start);
    if start > this.s.count start = this.s.count;

    end := this.s.count;

    if arguments.count > 1 {
        end = cast(int) value_to_number(arguments[1]);

        if end < 0            end = max(0, this.s.count + end);
        if end > this.s.count end = this.s.count;
    }

    if start >= end return .{ type = .STRING, s = "" };

    result           := slice(this.s, start, end - start);
    allocated_result := allocate_string(vm, result);

    return .{ type = .STRING, s = allocated_result };
}

string_replace :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .STRING return .{ type = .UNDEFINED };
    if arguments.count < 2 return this;

    #if EXTENSIONS & .REGEXP {
        if arguments[0].type == .OBJECT && arguments[0].object && arguments[0].object.kind == .REGEXP {
            regexp_object := arguments[0].object;
            flags_value := get_property_or_undefined(vm, regexp_object, "flags");
            flags := ifx flags_value.type == .STRING then flags_value.s else "";
            is_global := contains(flags, "g");

            is_function_replace := arguments[1].type == .FUNCTION || arguments[1].type == .NATIVE_FUNCTION;
            replace_value_string := "";
            if !is_function_replace {
                replace_value_string = value_to_string(vm, arguments[1]);
            }

            builder: String_Builder;
            builder.allocator = temp;

            captures := NewArray(regexp_object.regexp.capture_count + 1, RegExp.RegExp_Span,, temp);
            last_position := 0;
            last_index := 0;

            while last_index <= this.s.count {
                matched := RegExp.match(*regexp_object.regexp, this.s, captures, last_index, false);
                if !matched break;

                match_index := captures[0].start;
                match_length := captures[0].end - captures[0].start;

                append(*builder, slice(this.s, last_position, match_index - last_position));

                if is_function_replace {
                    function_arguments: [..] Value;
                    function_arguments.allocator = temp;
                    for captured_span: captures {
                        if captured_span.matched {
                            captured_text := slice(this.s, captured_span.start, captured_span.end - captured_span.start);
                            array_add(*function_arguments, Value.{ type = .STRING, s = allocate_string(vm, captured_text) });
                        } else {
                            array_add(*function_arguments, Value.{ type = .UNDEFINED });
                        }
                    }
                    array_add(*function_arguments, Value.{ type = .NUMBER, number = cast(float64) match_index });
                    array_add(*function_arguments, this);
                    function_result := call_value(vm, .{}, arguments[1], function_arguments);
                    if vm.has_exception return .{};
                    append(*builder, value_to_string(vm, function_result));
                } else {
                    append(*builder, replace_value_string);
                }

                last_position = match_index + match_length;

                if !is_global break;

                if match_length == 0 {
                    if match_index >= this.s.count break;
                    append(*builder, slice(this.s, match_index, 1));
                    last_position = match_index + 1;
                    last_index = last_position;
                } else {
                    last_index = match_index + match_length;
                }
            }

            append(*builder, slice(this.s, last_position, this.s.count - last_position));

            result := allocate_string_from_builder(vm, *builder);
            return .{ type = .STRING, s = result };
        }
    }

    search_value  := value_to_string(vm, arguments[0]);
    replace_value := value_to_string(vm, arguments[1]);

    index := find_index_from_left(this.s, search_value);
    if index == -1 return this;

    builder: String_Builder;
    builder.allocator = temp;

    append(*builder, slice(this.s, 0, index));
    append(*builder, replace_value);
    append(*builder, slice(this.s, index + search_value.count, this.s.count - (index + search_value.count)));

    result := allocate_string_from_builder(vm, *builder);
    return .{ type = .STRING, s = result };
}

string_pad_start :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .STRING return .{ type = .UNDEFINED };
    if arguments.count == 0 return this;

    target_length := cast(int) value_to_number(arguments[0]);
    if target_length <= this.s.count return this;

    padding_string := " ";

    if arguments.count > 1 {
        padding_string = value_to_string(vm, arguments[1]);
        if padding_string == "" return this;
    }

    needed := target_length - this.s.count;

    builder: String_Builder;
    builder.allocator = temp;

    while needed > 0 {
        if needed >= padding_string.count {
            append(*builder, padding_string);
            needed -= padding_string.count;
        } else {
            append(*builder, slice(padding_string, 0, needed));
            needed = 0;
        }
    }

    append(*builder, this.s);

    result := allocate_string_from_builder(vm, *builder);
    return .{ type = .STRING, s = result };
}

string_pad_end :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .STRING return .{ type = .UNDEFINED };
    if arguments.count == 0 return this;

    target_length := cast(int) value_to_number(arguments[0]);
    if target_length <= this.s.count return this;

    padding_string := " ";

    if arguments.count > 1 {
        padding_string = value_to_string(vm, arguments[1]);
        if padding_string == "" return this;
    }

    needed := target_length - this.s.count;

    builder: String_Builder;
    builder.allocator = temp;

    append(*builder, this.s);

    while needed > 0 {
        if needed >= padding_string.count {
            append(*builder, padding_string);
            needed -= padding_string.count;
        } else {
            append(*builder, slice(padding_string, 0, needed));
            needed = 0;
        }
    }

    result := allocate_string_from_builder(vm, *builder);
    return .{ type = .STRING, s = result };
}

string_trim_start :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .STRING return .{ type = .UNDEFINED };

    result           := trim_left_ecma_whitespace(this.s);
    allocated_result := allocate_string(vm, result);

    return .{ type = .STRING, s = allocated_result };
}

string_trim_end :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .STRING return .{ type = .UNDEFINED };

    result           := trim_right_ecma_whitespace(this.s);
    allocated_result := allocate_string(vm, result);

    return .{ type = .STRING, s = allocated_result };
}

string_at :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .STRING return .{ type = .UNDEFINED };
    if arguments.count == 0 return .{ type = .UNDEFINED };

    index := cast(int) value_to_number(arguments[0]);
    if index < 0 index = this.s.count + index;

    if index < 0 || index >= this.s.count return .{ type = .UNDEFINED };

    result           := slice(this.s, index, 1);
    allocated_result := allocate_string(vm, result);

    return .{ type = .STRING, s = allocated_result };
}

string_to_string :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .OBJECT && this.object.kind == .STRING_WRAPPER return this.object.primitive_value;
    if this.type == .STRING return this;

    throw_exception(vm, "TypeError: String.prototype.toString requires that 'this' be a String");
    return .{};
}

string_value_of :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .OBJECT && this.object.kind == .STRING_WRAPPER return this.object.primitive_value;
    if this.type == .STRING return this;

    throw_exception(vm, "TypeError: String.prototype.valueOf requires that 'this' be a String");
    return .{};
}

string_concat :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .UNDEFINED || this.type == .NULL {
        throw_exception(vm, "TypeError: String.prototype.concat called on null or undefined");
        return .{};
    }
    this_string := abstract_to_string(vm, this);
    if vm.has_exception return .{};

    builder: String_Builder;
    append(*builder, this_string);

    for argument: arguments {
        argument_string := abstract_to_string(vm, argument);
        if vm.has_exception {
            free_buffers(*builder);
            return .{};
        }
        append(*builder, argument_string);
    }

    result_string := allocate_string_from_builder(vm, *builder);
    free_buffers(*builder);
    return .{ type = .STRING, s = result_string };
}

string_char_code_at :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .STRING return .{ type = .NUMBER, number = not_a_number_value };
    index := 0;
    if arguments.count > 0 index = cast(int) value_to_number(arguments[0]);
    if index < 0 || index >= this.s.count return .{ type = .NUMBER, number = not_a_number_value };
    return .{ type = .NUMBER, number = cast(float64) cast(u8) this.s[index] };
}

string_from_char_code :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count == 0 return .{ type = .STRING, s = "" };

    if arguments.count <= 4 {
        stack_buffer: [16] u8;
        buffer_length: s64 = 0;
        for argument: arguments {
            number_value: float64 = ---;
            if argument.type == .NUMBER number_value = argument.number;
            else number_value = value_to_number(argument);

            if isnan(number_value) || isinf(number_value) then number_value = 0;
            code_unit := cast(u16) ((cast(s64) number_value) & 0xFFFF);
            if code_unit < 0x80 {
                stack_buffer[buffer_length] = cast(u8) code_unit;
                buffer_length += 1;
            } else if code_unit < 0x800 {
                stack_buffer[buffer_length]     = cast(u8) (0xC0 | (code_unit >> 6));
                stack_buffer[buffer_length + 1] = cast(u8) (0x80 | (code_unit & 0x3F));
                buffer_length += 2;
            } else {
                stack_buffer[buffer_length]     = cast(u8) (0xE0 | (code_unit >> 12));
                stack_buffer[buffer_length + 1] = cast(u8) (0x80 | ((code_unit >> 6) & 0x3F));
                stack_buffer[buffer_length + 2] = cast(u8) (0x80 | (code_unit & 0x3F));
                buffer_length += 3;
            }
        }
        result_string := allocate_string(vm, string.{buffer_length, stack_buffer.data});
        return .{ type = .STRING, s = result_string };
    }

    builder: String_Builder;
    for argument: arguments {
        number_value: float64 = ---;
        if argument.type == .NUMBER number_value = argument.number;
        else number_value = value_to_number(argument);

        if isnan(number_value) || isinf(number_value) then number_value = 0;
        code_unit := cast(u16) ((cast(s64) number_value) & 0xFFFF);
        if code_unit < 0x80 {
            append(*builder, cast(u8) code_unit);
        } else if code_unit < 0x800 {
            append(*builder, cast(u8) (0xC0 | (code_unit >> 6)));
            append(*builder, cast(u8) (0x80 | (code_unit & 0x3F)));
        } else {
            append(*builder, cast(u8) (0xE0 | (code_unit >> 12)));
            append(*builder, cast(u8) (0x80 | ((code_unit >> 6) & 0x3F)));
            append(*builder, cast(u8) (0x80 | (code_unit & 0x3F)));
        }
    }
    result_string := allocate_string_from_builder(vm, *builder);
    free_buffers(*builder);
    return .{ type = .STRING, s = result_string };
}

string_from_code_point :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    builder: String_Builder;
    for argument: arguments {
        number_value := value_to_number(argument);
        if isnan(number_value) || isinf(number_value) || number_value < 0 || number_value > 0x10FFFF || (number_value != floor(number_value)) {
            throw_exception(vm, "RangeError: Invalid code point");
            free_buffers(*builder);
            return .{};
        }
        code_point := cast(u32) number_value;
        if code_point < 0x80 {
            append(*builder, cast(u8) code_point);
        } else if code_point < 0x800 {
            append(*builder, cast(u8) (0xC0 | (code_point >> 6)));
            append(*builder, cast(u8) (0x80 | (code_point & 0x3F)));
        } else if code_point < 0x10000 {
            append(*builder, cast(u8) (0xE0 | (code_point >> 12)));
            append(*builder, cast(u8) (0x80 | ((code_point >> 6) & 0x3F)));
            append(*builder, cast(u8) (0x80 | (code_point & 0x3F)));
        } else if code_point <= 0x10FFFF {
            append(*builder, cast(u8) (0xF0 | (code_point >> 18)));
            append(*builder, cast(u8) (0x80 | ((code_point >> 12) & 0x3F)));
            append(*builder, cast(u8) (0x80 | ((code_point >> 6) & 0x3F)));
            append(*builder, cast(u8) (0x80 | (code_point & 0x3F)));
        }
    }
    result_string := allocate_string_from_builder(vm, *builder);
    free_buffers(*builder);
    return .{ type = .STRING, s = result_string };
}
