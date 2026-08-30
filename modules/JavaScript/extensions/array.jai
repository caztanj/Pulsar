init_vm_array :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "Array", array_constructor, *vm.array_prototype, length = 1.0);
    if !object return;

    add_instance_method(vm, prototype, "at",        array_at);
    add_instance_method(vm, prototype, "concat",    array_concat);
    add_instance_method(vm, prototype, "every",     array_every);
    add_instance_method(vm, prototype, "fill",      array_fill);
    add_instance_method(vm, prototype, "filter",    array_filter);
    add_instance_method(vm, prototype, "find",      array_find);
    add_instance_method(vm, prototype, "findIndex", array_find_index);
    add_instance_method(vm, prototype, "flat",      array_flat);
    add_instance_method(vm, prototype, "flatMap",   array_flat_map);
    add_instance_method(vm, prototype, "forEach",   array_for_each);
    add_instance_method(vm, prototype, "includes",  array_includes);
    add_instance_method(vm, prototype, "indexOf",   array_index_of);
    add_instance_method(vm, prototype, "join",      array_join);
    add_instance_method(vm, prototype, "map",       array_map);
    add_instance_method(vm, prototype, "pop",       array_pop);
    add_instance_method(vm, prototype, "push",      array_push);
    add_instance_method(vm, prototype, "reduce",    array_reduce);
    add_instance_method(vm, prototype, "reverse",   array_reverse);
    add_instance_method(vm, prototype, "shift",     array_shift);
    add_instance_method(vm, prototype, "slice",     array_slice);
    add_instance_method(vm, prototype, "some",      array_some);
    add_instance_method(vm, prototype, "sort",      array_sort);
    add_instance_method(vm, prototype, "splice",    array_splice);
    add_instance_method(vm, prototype, "unshift",   array_unshift);
    add_instance_method(vm, prototype, "toString",  array_to_string);

    if !vm.array_iterator_prototype {
        vm.array_iterator_prototype = allocate_object(vm);
        vm.array_iterator_prototype.prototype = vm.iterator_prototype;
        add_instance_method(vm, vm.array_iterator_prototype, "next", array_iterator_next, length = 0.0);
        add_static_property(vm, vm.array_iterator_prototype, "@@Symbol.toStringTag", Value.{ type = .STRING, s = "Array Iterator" }, writable = false, enumerable = false, configurable = true);
    }

    add_instance_method(vm, prototype, "values",           array_values_method);
    add_instance_method(vm, prototype, "keys",             array_keys_method);
    add_instance_method(vm, prototype, "entries",          array_entries_method);

    found_values, values_val := lookup_property(vm, prototype, "values");
    if found_values {
        set_object_property(vm, prototype, "@@Symbol.iterator", values_val);
        set_object_property(vm, prototype, make_attr_name("attr_enumerable_", "@@Symbol.iterator"), .{ type = .BOOLEAN, boolean = false });
    }

    add_static_method(vm, object, "from",    array_from);
    add_static_method(vm, object, "isArray", array_is_array);
    add_static_method(vm, object, "of",      array_of);
}

array_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    object := allocate_object(vm);

    object.kind       = .ARRAY;
    object.prototype  = vm.array_prototype;

    if arguments.count == 0 return .{ type = .ARRAY, object = object };

    if arguments.count == 1 {
        argument := arguments[0];

        if argument.type == .NUMBER {
            length := argument.number;

            if length < 0 || length >= 4294967295 || length != cast(float64) cast(u32) length {
                throw_exception(vm, "RangeError: Invalid array length");
                return .{};
            }

            array_resize(*object.elements, cast(int) length);

            for 0..cast(int) length - 1 object.elements[it] = .{ type = .EMPTY };

            return .{ type = .ARRAY, object = object };
        } else {
            array_add(*object.elements, argument);

            return .{ type = .ARRAY, object = object };
        }
    }

    for arguments array_add(*object.elements, it);

    return .{ type = .ARRAY, object = object };
}

array_is_array :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count == 0 return .{ type = .BOOLEAN, boolean = false };

    argument := arguments[0];
    ok, is_arr := is_array_value(vm, argument);
    if !ok return .{};

    return .{ type = .BOOLEAN, boolean = is_arr };
}

array_push :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if (this.type == .ARRAY || (this.type == .OBJECT && this.object.kind == .ARRAY)) && this.object {
        for arguments array_add(*this.object.elements, it);

        return .{ type = .NUMBER, number = cast(float64) this.object.elements.count };
    }

    return .{ type = .NUMBER, number = 0.0 };
}

array_pop :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if (this.type == .ARRAY || (this.type == .OBJECT && this.object.kind == .ARRAY)) && this.object {
        if this.object.elements.count > 0 {
            value := this.object.elements[this.object.elements.count - 1];

            this.object.elements.count -= 1;

            return value;
        }
    }

    return .{ type = .UNDEFINED };
}

array_join :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if (this.type == .ARRAY || (this.type == .OBJECT && this.object.kind == .ARRAY)) && this.object {
        separator := ",";

        if arguments.count > 0 && arguments[0].type == .STRING separator = arguments[0].s;

        builder: String_Builder;
        builder.allocator = temp;

        for this.object.elements {
            if it_index > 0 append(*builder, separator);
            append(*builder, value_to_string(vm, it));
        }

        result := allocate_string_from_builder(vm, *builder);
        return .{ type = .STRING, s = result };
    }

    return .{ type = .STRING, s = "" };
}

array_shift :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if (this.type == .ARRAY || (this.type == .OBJECT && this.object.kind == .ARRAY)) && this.object {
        if this.object.elements.count > 0 {
            value := this.object.elements[0];

            array_ordered_remove_by_index(*this.object.elements, 0);

            return value;
        }
    }

    return .{ type = .UNDEFINED };
}

array_unshift :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if (this.type == .ARRAY || (this.type == .OBJECT && this.object.kind == .ARRAY)) && this.object {
        for < i: 0..arguments.count - 1 array_insert_at(*this.object.elements, arguments[i], 0);

        return .{ type = .NUMBER, number = cast(float64) this.object.elements.count };
    }

    return .{ type = .NUMBER, number = 0.0 };
}

array_index_of :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if (this.type == .ARRAY || (this.type == .OBJECT && this.object.kind == .ARRAY)) && this.object {
        if arguments.count == 0 return .{ type = .NUMBER, number = -1.0 };

        search_element := arguments[0];

        from_index := 0;
        if arguments.count > 1 && arguments[1].type == .NUMBER {
            from_index = cast(int) arguments[1].number;
            if from_index < 0 from_index = max(0, this.object.elements.count + from_index);
        }

        for i: from_index..this.object.elements.count-1 {
            if values_strict_equal(this.object.elements[i], search_element) return .{ type = .NUMBER, number = cast(float64) i };
        }
    }

    return .{ type = .NUMBER, number = -1.0 };
}

array_for_each :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if (this.type == .ARRAY || (this.type == .OBJECT && this.object.kind == .ARRAY)) && this.object {
        if arguments.count == 0 return .{ type = .UNDEFINED };

        callback := arguments[0];
        if callback.type != .FUNCTION && callback.type != .NATIVE_FUNCTION return .{ type = .UNDEFINED };

        this_argument := ifx arguments.count > 1 then arguments[1] else Value.{};

        object := this.object;
        len := object.elements.count;
        for i: 0..len-1 {
            if i >= object.elements.count break;
            val := object.elements[i];
            if val.type == .EMPTY continue;

            arguments: [3] Value = .[val, .{ type = .NUMBER, number = cast(float64) i }, this];
            call_value(vm, this_argument, callback, arguments);
            if vm.has_exception return .{};
        }
    }

    return .{ type = .UNDEFINED };
}

array_map :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if (this.type == .ARRAY || (this.type == .OBJECT && this.object.kind == .ARRAY)) && this.object {
        if arguments.count == 0 return .{ type = .UNDEFINED };

        callback := arguments[0];
        if callback.type != .FUNCTION && callback.type != .NATIVE_FUNCTION return .{ type = .UNDEFINED };

        this_argument := ifx arguments.count > 1 then arguments[1] else Value.{};

        object           := allocate_object(vm);
        object.kind       = .ARRAY;
        object.prototype  = vm.array_prototype;

        len := this.object.elements.count;
        for i: 0..len-1 {
            val := ifx i < this.object.elements.count then this.object.elements[i] else Value.{ type = .EMPTY };
            if val.type == .EMPTY {
                array_add(*object.elements, .{ type = .EMPTY });
                continue;
            }

            arguments: [3] Value = .[val, .{ type = .NUMBER, number = cast(float64) i }, this];
            result := call_value(vm, this_argument, callback, arguments);
            if vm.has_exception return .{};

            array_add(*object.elements, result);
        }

        return .{ type = .ARRAY, object = object };
    }

    return .{ type = .UNDEFINED };
}

array_filter :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if (this.type == .ARRAY || (this.type == .OBJECT && this.object.kind == .ARRAY)) && this.object {
        if arguments.count == 0 return .{ type = .UNDEFINED };

        callback := arguments[0];
        if callback.type != .FUNCTION && callback.type != .NATIVE_FUNCTION return .{ type = .UNDEFINED };

        this_argument := ifx arguments.count > 1 then arguments[1] else Value.{};

        object := allocate_object(vm);
        object.kind       = .ARRAY;
        object.prototype  = vm.array_prototype;

        len := this.object.elements.count;
        for i: 0..len-1 {
            if i >= this.object.elements.count break;
            val := this.object.elements[i];
            if val.type == .EMPTY continue;

            arguments: [3] Value = .[val, .{ type = .NUMBER, number = cast(float64) i }, this];
            result := call_value(vm, this_argument, callback, arguments);
            if vm.has_exception return .{};

            if is_truthy(result) array_add(*object.elements, val);
        }

        return .{ type = .ARRAY, object = object };
    }

    return .{ type = .UNDEFINED };
}

array_slice :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if (this.type == .ARRAY || (this.type == .OBJECT && this.object.kind == .ARRAY)) && this.object {
        start := 0;

        if arguments.count > 0 && arguments[0].type == .NUMBER {
            start = cast(int) arguments[0].number;
            if start < 0 start = max(0, this.object.elements.count + start);
        }

        end := this.object.elements.count;

        if arguments.count > 1 && arguments[1].type == .NUMBER {
            end = cast(int) arguments[1].number;
            if end < 0 end = this.object.elements.count + end;
        }

        start = clamp(start, 0, this.object.elements.count);
        end   = clamp(end, start, this.object.elements.count);

        object := allocate_object(vm);

        object.kind       = .ARRAY;
        object.prototype  = vm.array_prototype;

        for start..end - 1 array_add(*object.elements, this.object.elements[it]);

        return .{ type = .ARRAY, object = object };
    }

    return .{ type = .UNDEFINED };
}

array_reduce :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if (this.type == .ARRAY || (this.type == .OBJECT && this.object.kind == .ARRAY)) && this.object {
        if arguments.count == 0 {
            throw_exception(vm, "TypeError: Array.prototype.reduce callback must be a function");
            return .{};
        }

        callback := arguments[0];
        if callback.type != .FUNCTION && callback.type != .NATIVE_FUNCTION {
            throw_exception(vm, "TypeError: Array.prototype.reduce callback must be a function");
            return .{};
        }

        object := this.object;
        len := object.elements.count;

        accumulator: Value;
        k := 0;
        k_present := false;

        if arguments.count >= 2 {
            accumulator = arguments[1];
            k_present = true;
        } else {
            while k < len {
                if k < object.elements.count && object.elements[k].type != .EMPTY {
                    accumulator = object.elements[k];
                    k_present = true;
                    k += 1;
                    break;
                }
                k += 1;
            }
            if !k_present {
                throw_exception(vm, "TypeError: Reduce of empty array with no initial value");
                return .{};
            }
        }

        while k < len {
            if k < object.elements.count && object.elements[k].type != .EMPTY {
                k_val := object.elements[k];
                args: [4] Value = .[accumulator, k_val, .{ type = .NUMBER, number = cast(float64) k }, this];
                accumulator = call_value(vm, .{}, callback, args);
                if vm.has_exception return .{};
            }
            k += 1;
        }

        return accumulator;
    }

    return .{ type = .UNDEFINED };
}

array_every :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if (this.type == .ARRAY || (this.type == .OBJECT && this.object.kind == .ARRAY)) && this.object {
        if arguments.count == 0 return .{ type = .BOOLEAN, boolean = true };

        callback := arguments[0];
        if callback.type != .FUNCTION && callback.type != .NATIVE_FUNCTION return .{ type = .BOOLEAN, boolean = true };

        this_argument := ifx arguments.count > 1 then arguments[1] else Value.{};

        object := this.object;
        len := object.elements.count;

        for i: 0..len-1 {
            if i >= object.elements.count break;
            val := object.elements[i];
            if val.type == .EMPTY continue;

            args: [3] Value = .[val, .{ type = .NUMBER, number = cast(float64) i }, this];
            result := call_value(vm, this_argument, callback, args);
            if vm.has_exception return .{};

            if !is_truthy(result) return .{ type = .BOOLEAN, boolean = false };
        }
    }

    return .{ type = .BOOLEAN, boolean = true };
}

array_some :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if (this.type == .ARRAY || (this.type == .OBJECT && this.object.kind == .ARRAY)) && this.object {
        if arguments.count == 0 return .{ type = .BOOLEAN, boolean = false };

        callback := arguments[0];
        if callback.type != .FUNCTION && callback.type != .NATIVE_FUNCTION return .{ type = .BOOLEAN, boolean = false };

        this_argument := ifx arguments.count > 1 then arguments[1] else Value.{};

        object := this.object;
        len := object.elements.count;

        for i: 0..len-1 {
            if i >= object.elements.count break;
            val := object.elements[i];
            if val.type == .EMPTY continue;

            args: [3] Value = .[val, .{ type = .NUMBER, number = cast(float64) i }, this];
            result := call_value(vm, this_argument, callback, args);
            if vm.has_exception return .{};

            if is_truthy(result) return .{ type = .BOOLEAN, boolean = true };
        }
    }

    return .{ type = .BOOLEAN, boolean = false };
}

array_find :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if (this.type == .ARRAY || (this.type == .OBJECT && this.object.kind == .ARRAY)) && this.object {
        if arguments.count == 0 return .{ type = .UNDEFINED };

        callback := arguments[0];
        if callback.type != .FUNCTION && callback.type != .NATIVE_FUNCTION return .{ type = .UNDEFINED };

        this_argument := ifx arguments.count > 1 then arguments[1] else Value.{};

        object := this.object;
        len := object.elements.count;

        for i: 0..len-1 {
            val := ifx i < object.elements.count then object.elements[i] else Value.{ type = .UNDEFINED };
            if val.type == .EMPTY val = .{ type = .UNDEFINED };

            args: [3] Value = .[val, .{ type = .NUMBER, number = cast(float64) i }, this];
            result := call_value(vm, this_argument, callback, args);
            if vm.has_exception return .{};

            if is_truthy(result) return val;
        }
    }

    return .{ type = .UNDEFINED };
}

array_find_index :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if (this.type == .ARRAY || (this.type == .OBJECT && this.object.kind == .ARRAY)) && this.object {
        if arguments.count == 0 return .{ type = .NUMBER, number = -1.0 };

        callback := arguments[0];
        if callback.type != .FUNCTION && callback.type != .NATIVE_FUNCTION return .{ type = .NUMBER, number = -1.0 };

        this_argument := ifx arguments.count > 1 then arguments[1] else Value.{};

        object := this.object;
        len := object.elements.count;

        for i: 0..len-1 {
            val := ifx i < object.elements.count then object.elements[i] else Value.{ type = .UNDEFINED };
            if val.type == .EMPTY val = .{ type = .UNDEFINED };

            args: [3] Value = .[val, .{ type = .NUMBER, number = cast(float64) i }, this];
            result := call_value(vm, this_argument, callback, args);
            if vm.has_exception return .{};

            if is_truthy(result) return .{ type = .NUMBER, number = cast(float64) i };
        }
    }

    return .{ type = .NUMBER, number = -1.0 };
}

array_includes :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if (this.type == .ARRAY || (this.type == .OBJECT && this.object.kind == .ARRAY)) && this.object {
        if arguments.count == 0 return .{ type = .BOOLEAN, boolean = false };

        search_element := arguments[0];

        from_index := 0;

        if arguments.count > 1 && arguments[1].type == .NUMBER {
            from_index = cast(int) arguments[1].number;
            if from_index < 0 from_index = max(0, this.object.elements.count + from_index);
        }

        for from_index..this.object.elements.count - 1 {
            if values_strict_equal(this.object.elements[it], search_element) return .{ type = .BOOLEAN, boolean = true };
        }
    }

    return .{ type = .BOOLEAN, boolean = false };
}

array_sort :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if (this.type == .ARRAY || (this.type == .OBJECT && this.object.kind == .ARRAY)) && this.object {
        object := this.object;

        if object.elements.count <= 1 return this;

        compare_function := ifx arguments.count > 0 then arguments[0] else Value.{};

        quicksort(vm, object.elements, 0, object.elements.count - 1, compare_function);
    }

    return this;
}

quicksort :: (vm: *Vm, array: [] Value, low: int, high: int, compare_function: Value) {
    if low < high {
        p := partition(vm, array, low, high, compare_function);

        if vm.has_exception return;

        quicksort(vm, array, low, p, compare_function);

        if vm.has_exception return;

        quicksort(vm, array, p + 1, high, compare_function);
    }
}

partition :: (vm: *Vm, array: [] Value, low: int, high: int, compare_function: Value) -> int {
    pivot := array[low + (high - low) / 2];

    i := low - 1;
    j := high + 1;

    while true {
        while true {
            i += 1;

            if compare_values_for_sort(vm, array[i], pivot, compare_function) >= 0 break;
            if vm.has_exception return 0;
        }

        while true {
            j -= 1;
            if compare_values_for_sort(vm, array[j], pivot, compare_function) <= 0 break;
            if vm.has_exception return 0;
        }

        if i >= j return j;

        temporary := array[i];

        array[i] = array[j];
        array[j] = temporary;
    }

    return 0;
}

compare_values_for_sort :: (vm: *Vm, value_1: Value, value_2: Value, compare_function: Value) -> int {
    if compare_function.type == .FUNCTION || compare_function.type == .NATIVE_FUNCTION {
        arguments: [2] Value = .[value_1, value_2];

        result := call_value(vm, .{}, compare_function, arguments);

        if vm.has_exception return 0;

        number := value_to_number(result);

        if isnan(number) return 0;

        return cast(int) number;
    } else {
        string_1 := value_to_string(vm, value_1);
        string_2 := value_to_string(vm, value_2);

        return compare(string_1, string_2);
    }
}

array_reverse :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if (this.type == .ARRAY || (this.type == .OBJECT && this.object.kind == .ARRAY)) && this.object {
        object := this.object;

        for i: 0..object.elements.count / 2 - 1 {
            j := object.elements.count - 1 - i;

            temporary := object.elements[i];

            object.elements[i] = object.elements[j];
            object.elements[j] = temporary;
        }
    }

    return this;
}

array_concat :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    object := allocate_object(vm);

    object.kind       = .ARRAY;
    object.prototype  = vm.array_prototype;

    if (this.type == .ARRAY || (this.type == .OBJECT && this.object.kind == .ARRAY)) && this.object {
        for this.object.elements array_add(*object.elements, it);
    } else {
        array_add(*object.elements, this);
    }

    for arguments {
        if (it.type == .ARRAY || (it.type == .OBJECT && it.object.kind == .ARRAY)) && it.object {
            for value: it.object.elements array_add(*object.elements, value);
        } else {
            array_add(*object.elements, it);
        }
    }

    return .{ type = .ARRAY, object = object };
}

array_splice :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if !(this.type == .ARRAY || (this.type == .OBJECT && this.object.kind == .ARRAY)) || !this.object return .{ type = .UNDEFINED };

    start := 0;

    if arguments.count > 0 {
        start = cast(int) value_to_number(arguments[0]);

        if start < 0 start = max(0, this.object.elements.count + start);
        else         start = min(start, this.object.elements.count);
    }

    delete_count := this.object.elements.count - start;

    if arguments.count > 1 {
        delete_count = cast(int) value_to_number(arguments[1]);
        delete_count = clamp(delete_count, 0, this.object.elements.count - start);
    }

    removed_object := allocate_object(vm);

    removed_object.kind       = .ARRAY;
    removed_object.prototype  = vm.array_prototype;

    for 0..delete_count - 1 array_add(*removed_object.elements, this.object.elements[start + it]);
    for 0..delete_count - 1 array_ordered_remove_by_index(*this.object.elements, start);

    if arguments.count > 2 {
        for 0..arguments.count - 3 array_insert_at(*this.object.elements, arguments[it + 2], start + it);
    }

    return .{ type = .ARRAY, object = removed_object };
}

array_at :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if !(this.type == .ARRAY || (this.type == .OBJECT && this.object.kind == .ARRAY)) || !this.object return .{ type = .UNDEFINED };

    if arguments.count == 0 return .{ type = .UNDEFINED };

    index := cast(int) value_to_number(arguments[0]);
    if index < 0 index = this.object.elements.count + index;

    if index < 0 || index >= this.object.elements.count return .{ type = .UNDEFINED };

    return this.object.elements[index];
}

array_fill :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if !(this.type == .ARRAY || (this.type == .OBJECT && this.object.kind == .ARRAY)) || !this.object return this;

    if arguments.count == 0 return this;

    value := arguments[0];
    start := 0;

    if arguments.count > 1 start = cast(int) value_to_number(arguments[1]);
    if start < 0           start = max(0, this.object.elements.count + start);
    else                   start = min(start, this.object.elements.count);

    end := this.object.elements.count;

    if arguments.count > 2 end = cast(int) value_to_number(arguments[2]);
    if                     end < 0 end = max(0, this.object.elements.count + end);
    else                   end = min(end, this.object.elements.count);

    for start..end - 1 this.object.elements[it] = value;

    return this;
}

array_from :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count == 0 return .{ type = .ARRAY, object = allocate_object(vm) };

    array_like := arguments[0];

    object := allocate_object(vm);

    object.kind       = .ARRAY;
    object.prototype  = vm.array_prototype;

    if array_like.type == .STRING {
        for 0..array_like.s.count - 1 {
            character           := slice(array_like.s, it, 1);
            allocated_character := allocate_string(vm, character);
            array_add(*object.elements, .{ type = .STRING, s = allocated_character });
        }
    } else if (array_like.type == .OBJECT || array_like.type == .ARRAY) && array_like.object {
        found, length_value := lookup_property(vm, array_like.object, "length");

        length := 0;

        if found length = cast(int) value_to_number(length_value);

        for 0..length - 1 {
            builder: String_Builder;
            builder.allocator = temp;

            print_to_builder(*builder, "%", it);

            index_string := builder_to_string(*builder,, temp);

            found, value := lookup_property(vm, array_like.object, index_string);

            if found array_add(*object.elements, value);
            else     array_add(*object.elements, .{ type = .UNDEFINED });
        }
    }

    return .{ type = .ARRAY, object = object };
}

array_of :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    object := allocate_object(vm);

    object.kind       = .ARRAY;
    object.prototype  = vm.array_prototype;

    for arguments array_add(*object.elements, it);

    return .{ type = .ARRAY, object = object };
}

array_flat :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if !(this.type == .ARRAY || (this.type == .OBJECT && this.object.kind == .ARRAY)) || !this.object return .{ type = .UNDEFINED };

    depth := 1;

    if arguments.count > 0 depth = cast(int) value_to_number(arguments[0]);

    object := allocate_object(vm);

    object.kind       = .ARRAY;
    object.prototype  = vm.array_prototype;

    flatten(vm, object, this.object.elements, depth);

    return .{ type = .ARRAY, object = object };
}

flatten :: (vm: *Vm, target: *Gc_Object, source: [] Value, depth: int) {
    for source {
        if depth > 0 && (it.type == .ARRAY || (it.type == .OBJECT && it.object.kind == .ARRAY)) && it.object {
            flatten(vm, target, it.object.elements, depth - 1);
        } else {
            array_add(*target.elements, it);
        }
    }
}

array_flat_map :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if !(this.type == .ARRAY || (this.type == .OBJECT && this.object.kind == .ARRAY)) || !this.object  return .{ type = .UNDEFINED };

    if arguments.count == 0 return .{ type = .UNDEFINED };

    callback := arguments[0];

    this_argument := ifx arguments.count > 1 then arguments[1] else Value.{};

    object := allocate_object(vm);

    object.kind       = .ARRAY;
    object.prototype  = vm.array_prototype;

    for this.object.elements {
        arguments: [3] Value = .[it, .{ type = .NUMBER, number = cast(float64) it_index }, this];

        result := call_value(vm, this_argument, callback, arguments);

        if vm.has_exception return .{};

        if (result.type == .ARRAY || (result.type == .OBJECT && result.object.kind == .ARRAY)) && result.object {
            for result.object.elements array_add(*object.elements, it);
        } else {
            array_add(*object.elements, result);
        }
    }

    return .{ type = .ARRAY, object = object };
}

array_to_string :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .UNDEFINED || this.type == .NULL {
        throw_exception(vm, "TypeError: Cannot convert undefined or null to object");
        return .{};
    }

    array_obj := this;
    if this.type != .OBJECT && this.type != .ARRAY {
        array_obj = object_constructor(vm, .{}, .[this], false);
    }

    if (array_obj.type == .OBJECT || array_obj.type == .ARRAY) && array_obj.object {
        found, join_val := lookup_property(vm, array_obj.object, "join");
        if found && (join_val.type == .FUNCTION || join_val.type == .NATIVE_FUNCTION) {
            return call_value(vm, array_obj, join_val, .[]);
        }
    }

    return object_to_string(vm, array_obj, .[], false);
}

create_array_iterator :: (vm: *Vm, this: Value, iteration_kind: u8) -> Value {
    if this.type == .UNDEFINED || this.type == .NULL {
        throw_exception(vm, "TypeError: Cannot convert undefined or null to object");
        return .{};
    }

    obj_val := this;
    if this.type != .OBJECT && this.type != .ARRAY {
        obj_val = object_constructor(vm, .{}, .[this], false);
    }

    iter_obj := allocate_object(vm);
    iter_obj.kind = .ARRAY_ITERATOR;
    iter_obj.prototype = vm.array_iterator_prototype;
    iter_obj.iterated_object = obj_val.object;
    iter_obj.iterator_index = 0;
    iter_obj.iterator_kind = iteration_kind;

    return Value.{ type = .OBJECT, object = iter_obj };
}

array_entries_method :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    return create_array_iterator(vm, this, 0); // 0 = entries
}

array_keys_method :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    return create_array_iterator(vm, this, 1); // 1 = keys
}

array_values_method :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    return create_array_iterator(vm, this, 2); // 2 = values
}

array_iterator_next :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT || !this.object || this.object.kind != .ARRAY_ITERATOR {
        throw_exception(vm, "TypeError: Method Array Iterator.prototype.next called on incompatible receiver");
        return .{};
    }

    iter_obj := this.object;
    arr_obj := iter_obj.iterated_object;

    if !arr_obj {
        return create_iter_result_object(vm, Value.{ type = .UNDEFINED }, true);
    }

    len := 0;
    if arr_obj.kind == .ARRAY {
        len = arr_obj.elements.count;
    } else {
        len_val := get_property_or_undefined(vm, arr_obj, "length");
        if len_val.type == .NUMBER {
            len = cast(int) len_val.number;
            if len < 0 len = 0;
        }
    }

    index := iter_obj.iterator_index;

    if index >= len {
        iter_obj.iterated_object = null;
        return create_iter_result_object(vm, Value.{ type = .UNDEFINED }, true);
    }

    iter_obj.iterator_index = index + 1;

    if iter_obj.iterator_kind == 1 { // keys
        return create_iter_result_object(vm, Value.{ type = .NUMBER, number = cast(float64) index }, false);
    }

    val: Value;
    if arr_obj.kind == .ARRAY && index < arr_obj.elements.count {
        val = arr_obj.elements[index];
        if val.type == .EMPTY val = .{ type = .UNDEFINED };
    } else {
        val = get_property_or_undefined(vm, arr_obj, tprint("%", index));
    }

    if iter_obj.iterator_kind == 0 { // entries
        entry_arr := allocate_object(vm);
        entry_arr.kind = .ARRAY;
        entry_arr.prototype = vm.array_prototype;
        array_add(*entry_arr.elements, Value.{ type = .NUMBER, number = cast(float64) index });
        array_add(*entry_arr.elements, val);
        return create_iter_result_object(vm, Value.{ type = .ARRAY, object = entry_arr }, false);
    }

    return create_iter_result_object(vm, val, false);
}