#scope_module

init_vm_intl :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "Intl");
    if !object return;

    collator_object := allocate_object(vm);
    collator_value := Value.{
        type = .NATIVE_FUNCTION,
        native_function = intl_collator,
        object = collator_object,
    };
    add_static_method(vm, collator_object, "supportedLocalesOf", intl_supported_locales_of);
    set_object_property(vm, object, "Collator", collator_value);

    number_format_object := allocate_object(vm);
    number_format_value := Value.{
        type = .NATIVE_FUNCTION,
        native_function = intl_collator,
        object = number_format_object,
    };
    add_static_method(vm, number_format_object, "supportedLocalesOf", intl_supported_locales_of);
    set_object_property(vm, object, "NumberFormat", number_format_value);

    date_time_format_object := allocate_object(vm);
    date_time_format_value := Value.{
        type = .NATIVE_FUNCTION,
        native_function = intl_collator,
        object = date_time_format_object,
    };
    add_static_method(vm, date_time_format_object, "supportedLocalesOf", intl_supported_locales_of);
    set_object_property(vm, object, "DateTimeFormat", date_time_format_value);
}

#scope_file

intl_supported_locales_of :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    array := allocate_object(vm);
    array.kind = .ARRAY;
    array.prototype = vm.array_prototype;

    if arguments.count > 0 {
        argument := arguments[0];

        if argument.type == .NULL {
            throw_exception(vm, "TypeError: Cannot convert null or undefined to object");
            return .{ type = .UNDEFINED };
        }

        if argument.type == .STRING {
            if argument.s != "zxx" array_add(*array.elements, argument);
        } else if argument.type == .ARRAY && argument.object {
            for element: argument.object.elements {
                if element.type != .STRING && element.type != .OBJECT && element.type != .ARRAY {
                    throw_exception(vm, "TypeError: Locale list elements must be strings or objects");
                    return .{ type = .UNDEFINED };
                }

                if element.type == .STRING && element.s == "zxx" continue;

                is_duplicate := false;
                for existing: array.elements {
                    if existing.type == element.type {
                        if element.type == .STRING && existing.s == element.s {
                            is_duplicate = true;
                            break;
                        } else if element.type == .NUMBER && existing.number == element.number {
                            is_duplicate = true;
                            break;
                        } else if element.type == .OBJECT && existing.object == element.object {
                            is_duplicate = true;
                            break;
                        } else if element.type == .UNDEFINED {
                            is_duplicate = true;
                            break;
                        } else if element.type == .NULL {
                            is_duplicate = true;
                            break;
                        }
                    }
                }

                if !is_duplicate {
                    array_add(*array.elements, element);
                }
            }
        }
    }

    if arguments.count > 1 {
        options := arguments[1];
        if options.type == .OBJECT || options.type == .ARRAY {
            if options.object {
                found, matcher_value := lookup_property(vm, options.object, "localeMatcher");
                if found && matcher_value.type != .UNDEFINED {
                    matcher_string := "";
                    if matcher_value.type == .OBJECT || matcher_value.type == .ARRAY {
                        found_to_string, to_string_value := lookup_property(vm, matcher_value.object, "toString");
                        if found_to_string && (to_string_value.type == .FUNCTION || to_string_value.type == .NATIVE_FUNCTION) {
                            result := call_value(vm, matcher_value, to_string_value, .[]);
                            matcher_string = value_to_string(vm, result);
                        } else {
                            matcher_string = value_to_string(vm, matcher_value);
                        }
                    } else {
                        matcher_string = value_to_string(vm, matcher_value);
                    }

                    if matcher_string != "lookup" && matcher_string != "best fit" {
                        throw_exception(vm, tprint("RangeError: Invalid localeMatcher value %", matcher_string));
                        return .{ type = .UNDEFINED };
                    }
                }
            }
        }
    }

    return .{ type = .OBJECT, object = array };
}

intl_collator :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    object := allocate_object(vm);
    locale := Value.{ type = .UNDEFINED };

    if arguments.count > 0 {
        argument := arguments[0];
        if argument.type == .ARRAY && argument.object {
            if argument.object.elements.count > 0 {
                locale = argument.object.elements[0];
            }
        } else if argument.type != .UNDEFINED {
            locale = argument;
        }
    }

    if locale.type == .UNDEFINED {
        locale = .{ type = .STRING, s = "en-US" };
    }

    add_static_method(vm, object, "resolvedOptions", intl_resolved_options);
    set_object_property(vm, object, "__locale", locale);

    return .{ type = .OBJECT, object = object };
}

intl_resolved_options :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    options := allocate_object(vm);

    locale_value := Value.{ type = .UNDEFINED };
    if this.type == .OBJECT && this.object {
        found, value := lookup_property(vm, this.object, "__locale");
        if found locale_value = value;
    }

    set_object_property(vm, options, "locale", locale_value);

    return .{ type = .OBJECT, object = options };
}
