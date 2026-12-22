#scope_module

init_vm_object :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "Object", object_constructor, *vm.object_prototype, length = 1.0);
    if !object return;

    prototype.prototype = null;

    add_instance_method(vm, prototype, "toString",             object_to_string);
    add_instance_method(vm, prototype, "toLocaleString",       object_to_locale_string);
    add_instance_method(vm, prototype, "valueOf",              object_value_of);
    add_instance_method(vm, prototype, "hasOwnProperty",       object_has_own_property);
    add_instance_method(vm, prototype, "propertyIsEnumerable", object_property_is_enumerable);
    add_instance_method(vm, prototype, "isPrototypeOf",        object_is_prototype_of);

    add_static_method(vm, object, "setPrototypeOf",           object_set_prototype);
    add_static_method(vm, object, "getPrototypeOf",           object_get_prototype_of);
    add_static_method(vm, object, "defineProperty",           object_define_property);
    add_static_method(vm, object, "getOwnPropertyDescriptor", object_get_own_property_descriptor);
    add_static_method(vm, object, "create",                   object_create);
    add_static_method(vm, object, "freeze",                   object_freeze);
    add_static_method(vm, object, "seal",                     object_seal);
    add_static_method(vm, object, "keys",                     object_keys);
    add_static_method(vm, object, "values",                   object_values);
    add_static_method(vm, object, "entries",                  object_entries);
    add_static_method(vm, object, "assign",                   object_assign);
    add_static_method(vm, object, "getOwnPropertyNames",      object_get_own_property_names);
    add_static_method(vm, object, "getOwnPropertySymbols",    object_get_own_property_symbols);
    add_static_method(vm, object, "isExtensible",             object_is_extensible);
    add_static_method(vm, object, "preventExtensions",        object_prevent_extensions);
    add_static_method(vm, object, "is",                       object_is);
}

object_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if is_new && (this.type == .FUNCTION || this.type == .NATIVE_FUNCTION || (this.type == .OBJECT && this.object && this.object.kind == .PROXY)) && this.object != vm.current_native_callee.object {
        ok, prototype := get_prototype_from_constructor(vm, this, vm.object_prototype, "Object");
        if !ok return .{};
        object := allocate_object(vm);
        object.prototype = prototype;
        return .{ type = .OBJECT, object = object };
    }

    if arguments.count > 0 && arguments[0].type != .UNDEFINED && arguments[0].type != .NULL {
        argument := arguments[0];
        if argument.type == .OBJECT || argument.type == .ARRAY || argument.type == .FUNCTION || argument.type == .NATIVE_FUNCTION || argument.type == .GENERATOR {
            return argument;
        }

        if argument.type == .BOOLEAN {
            object := allocate_object(vm);
            object.kind = .BOOLEAN_WRAPPER;
            object.primitive_value = argument;
            object.prototype = vm.boolean_prototype;
            return .{ type = .OBJECT, object = object };
        }
        if argument.type == .NUMBER {
            object := allocate_object(vm);
            object.kind = .NUMBER_WRAPPER;
            object.primitive_value = argument;
            object.prototype = vm.number_prototype;
            return .{ type = .OBJECT, object = object };
        }
        if argument.type == .STRING {
            object := allocate_object(vm);
            object.kind = .STRING_WRAPPER;
            object.primitive_value = argument;
            object.prototype = vm.string_prototype;
            return .{ type = .OBJECT, object = object };
        }
        if argument.type == .BIGINT {
            object := allocate_object(vm);
            object.kind = .BIGINT_WRAPPER;
            object.primitive_value = argument;
            object.prototype = vm.bigint_prototype;
            return .{ type = .OBJECT, object = object };
        }
        if argument.type == .SYMBOL {
            object := allocate_object(vm);
            object.kind = .SYMBOL;
            object.primitive_value = argument;
            object.prototype = vm.symbol_prototype;
            return .{ type = .OBJECT, object = object };
        }
    }

    object := allocate_object(vm);
    object.prototype = vm.object_prototype;
    return .{ type = .OBJECT, object = object };
}

object_to_string :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .UNDEFINED return .{ type = .STRING, s = "[object Undefined]" };
    if this.type == .NULL      return .{ type = .STRING, s = "[object Null]" };

    target_object: *Gc_Object;
    builtin_tag := "Object";

    ok, is_array := is_array_value(vm, this);
    if !ok return .{};

    if is_array {
        builtin_tag = "Array";
        if this.type == .OBJECT || this.type == .ARRAY target_object = this.object;
    } else if this.type == .NUMBER {
        builtin_tag = "Number";
    } else if this.type == .STRING {
        builtin_tag = "String";
    } else if this.type == .BOOLEAN {
        builtin_tag = "Boolean";
    } else if this.type == .FUNCTION || this.type == .NATIVE_FUNCTION {
        builtin_tag = "Function";
        target_object = this.object;
    } else if this.type == .GENERATOR {
        builtin_tag = "Generator";
        target_object = this.generator_object;
    } else if this.type == .SYMBOL {
        builtin_tag = "Symbol";
    } else if this.type == .BIGINT {
        builtin_tag = "BigInt";
    } else if this.type == .OBJECT && this.object {
        target_object = this.object;
        kind := target_object.kind;
        if kind == .DATE || target_object == vm.date_prototype                                     builtin_tag = "Date";
        else if kind == .REGEXP || target_object == vm.regexp_prototype                           builtin_tag = "RegExp";
        else if kind == .BOOLEAN_WRAPPER || target_object == vm.boolean_prototype                 builtin_tag = "Boolean";
        else if kind == .NUMBER_WRAPPER || target_object == vm.number_prototype                   builtin_tag = "Number";
        else if kind == .STRING_WRAPPER || target_object == vm.string_prototype                   builtin_tag = "String";
        else if kind == .BIGINT_WRAPPER || target_object == vm.bigint_prototype                   builtin_tag = "BigInt";
        else if is_error_object(vm, target_object) || target_object == vm.error_prototype         builtin_tag = "Error";
        else if kind == .PROMISE                                                                  builtin_tag = "Promise";
        else if kind == .MAP || target_object == vm.map_prototype                                 builtin_tag = "Map";
        else if kind == .SET || target_object == vm.set_prototype                                 builtin_tag = "Set";
        else if kind == .WEAK_MAP || target_object == vm.weak_map_prototype                       builtin_tag = "WeakMap";
        else if kind == .WEAK_SET || target_object == vm.weak_set_prototype                       builtin_tag = "WeakSet";
        else if kind == .MAP_ITERATOR                                                             builtin_tag = "Map Iterator";
        else if kind == .SET_ITERATOR                                                             builtin_tag = "Set Iterator";
    }

    if target_object {
        found_tag, tag_value := lookup_property(vm, target_object, "@@Symbol.toStringTag");
        if vm.has_exception return .{};
        if found_tag && tag_value.type == .STRING {
            return .{ type = .STRING, s = allocate_string(vm, tprint("[object %]", tag_value.s)) };
        }
    }

    return .{ type = .STRING, s = allocate_string(vm, tprint("[object %]", builtin_tag)) };
}

#scope_file

object_is_prototype_of :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count == 0 return .{ type = .BOOLEAN, boolean = false };

    argument := arguments[0];
    argument_object: *Gc_Object;
    if argument.type == {
        case .OBJECT;          argument_object = argument.object;
        case .ARRAY;           argument_object = argument.object;
        case .FUNCTION;        argument_object = argument.object;
        case .NATIVE_FUNCTION; argument_object = argument.object;
        case .GENERATOR;       argument_object = argument.generator_object;
    }
    if !argument_object return .{ type = .BOOLEAN, boolean = false };

    this_object: *Gc_Object;
    if this.type == {
        case .OBJECT;          this_object = this.object;
        case .ARRAY;           this_object = this.object;
        case .FUNCTION;        this_object = this.object;
        case .NATIVE_FUNCTION; this_object = this.object;
        case .GENERATOR;       this_object = this.generator_object;
    }
    if !this_object return .{ type = .BOOLEAN, boolean = false };

    current := argument_object.prototype;
    while current {
        if current == this_object return .{ type = .BOOLEAN, boolean = true };
        current = current.prototype;
    }

    return .{ type = .BOOLEAN, boolean = false };
}

object_set_prototype :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count < 2 {
        throw_exception(vm, "TypeError: Object.setPrototypeOf requires at least 2 arguments");
        return .{ type = .UNDEFINED };
    }

    target    := arguments[0];
    prototype := arguments[1];

    if target.type == .UNDEFINED || target.type == .NULL {
        throw_exception(vm, "TypeError: Object.setPrototypeOf called on null or undefined");
        return .{ type = .UNDEFINED };
    }

    if prototype.type != .OBJECT && prototype.type != .ARRAY && prototype.type != .NULL {
        throw_exception(vm, "TypeError: Object prototype may only be an Object or null");
        return .{ type = .UNDEFINED };
    }

    if (target.type == .OBJECT || target.type == .ARRAY) && target.object {
        if target.object == vm.object_prototype {
            if prototype.type != .NULL {
                throw_exception(vm, "TypeError: Immutable prototype object '#<Object>' cannot have their prototype set");
                return .{ type = .UNDEFINED };
            }
        }

        if prototype.type == .OBJECT || prototype.type == .ARRAY {
            current := prototype.object;
            while current {
                if current == target.object {
                    throw_exception(vm, "TypeError: Cyclic __proto__ value");
                    return .{ type = .UNDEFINED };
                }
                current = current.prototype;
            }

            target.object.prototype = prototype.object;
        } else if prototype.type == .NULL {
            target.object.prototype = null;
        }
    }

    return target;
}

object_keys :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    result := allocate_object(vm);
    result.kind      = .ARRAY;
    result.prototype = vm.array_prototype;

    if arguments.count == 0 return .{ type = .ARRAY, object = result };

    argument := arguments[0];

    if argument.type != .OBJECT && argument.type != .ARRAY && argument.type != .FUNCTION && argument.type != .NATIVE_FUNCTION && argument.type != .GENERATOR {
        return .{ type = .ARRAY, object = result };
    }

    object := ifx argument.type == .GENERATOR then argument.generator_object else argument.object;
    if !object return .{ type = .ARRAY, object = result };

    seen_keys: Table(string, bool);
    seen_keys.allocator = temp;

    for object.elements {
        if it.type == .EMPTY continue;
        element_key := allocate_string(vm, tprint("%", it_index));
        if object.shape && object.shape.has_attributes {
            found_enumerable_attribute, enumerable_attribute_value := lookup_property(vm, object, make_attr_name("attr_enumerable_", element_key));
            if found_enumerable_attribute && enumerable_attribute_value.type == .BOOLEAN && !enumerable_attribute_value.boolean continue;
        }
        if !table_contains(*seen_keys, element_key) {
            array_add(*result.elements, Value.{ type = .STRING, s = element_key });
            table_add(*seen_keys, element_key, true);
        }
    }

    if object.shape {
        for object.shape.property_names {
            if starts_with(it, "@@") || starts_with(it, "attr_") continue;
            if it_index >= object.fields.count || object.fields[it_index].type == .EMPTY continue;

            property_name := it;
            if object.shape.has_accessors {
                if ends_with(it, "__getter__") || ends_with(it, "__setter__") {
                    property_name = slice(it, 0, it.count - 10);
                }
            }

            is_enumerable := true;
            if property_name == "cause" || property_name == "message" || property_name == "name" || property_name == "length" || property_name == "prototype" || property_name == "constructor" {
                is_enumerable = false;
            }

            if object.shape.has_attributes {
                found_enumerable_attribute, enumerable_attribute_value := lookup_property(vm, object, make_attr_name("attr_enumerable_", property_name));
                if found_enumerable_attribute && enumerable_attribute_value.type == .BOOLEAN {
                    is_enumerable = enumerable_attribute_value.boolean;
                }
            }

            if !is_enumerable continue;
            if !table_contains(*seen_keys, property_name) {
                array_add(*result.elements, Value.{ type = .STRING, s = property_name });
                table_add(*seen_keys, property_name, true);
            }
        }
    }

    return .{ type = .ARRAY, object = result };
}

object_values :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    result := allocate_object(vm);
    result.kind      = .ARRAY;
    result.prototype = vm.array_prototype;

    if arguments.count == 0 return .{ type = .ARRAY, object = result };

    argument := arguments[0];

    if argument.type != .OBJECT && argument.type != .ARRAY && argument.type != .FUNCTION && argument.type != .NATIVE_FUNCTION && argument.type != .GENERATOR {
        return .{ type = .ARRAY, object = result };
    }

    object := ifx argument.type == .GENERATOR then argument.generator_object else argument.object;
    if !object return .{ type = .ARRAY, object = result };

    for object.elements {
        if it.type == .UNDEFINED || it.type == .EMPTY continue;
        if object.shape && object.shape.has_attributes {
            found_enumerable_attribute, enumerable_attribute_value := lookup_property(vm, object, make_attr_name("attr_enumerable_", tprint("%", it_index)));
            if found_enumerable_attribute && enumerable_attribute_value.type == .BOOLEAN && !enumerable_attribute_value.boolean continue;
        }
        array_add(*result.elements, it);
    }

    if object.shape {
        for object.shape.property_names {
            if starts_with(it, "@@") || starts_with(it, "attr_") continue;
            if object.shape.has_accessors && (ends_with(it, "__getter__") || ends_with(it, "__setter__")) continue;
            if it == "cause" || it == "message" || it == "name" || it == "length" || it == "prototype" || it == "constructor" continue;

            if object.shape.has_attributes {
                found_enumerable_attribute, enumerable_attribute_value := lookup_property(vm, object, make_attr_name("attr_enumerable_", it));
                if found_enumerable_attribute && enumerable_attribute_value.type == .BOOLEAN && !enumerable_attribute_value.boolean continue;
            }

            if it_index >= object.fields.count continue;
            if object.fields[it_index].type == .EMPTY || object.fields[it_index].type == .UNDEFINED continue;

            array_add(*result.elements, object.fields[it_index]);
        }
    }

    return .{ type = .ARRAY, object = result };
}

object_entries :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    result := allocate_object(vm);
    result.kind      = .ARRAY;
    result.prototype = vm.array_prototype;

    if arguments.count == 0 return .{ type = .ARRAY, object = result };

    argument := arguments[0];

    if argument.type != .OBJECT && argument.type != .ARRAY && argument.type != .FUNCTION && argument.type != .NATIVE_FUNCTION && argument.type != .GENERATOR {
        return .{ type = .ARRAY, object = result };
    }

    object := ifx argument.type == .GENERATOR then argument.generator_object else argument.object;
    if !object return .{ type = .ARRAY, object = result };

    for object.elements {
        if it.type == .UNDEFINED || it.type == .EMPTY continue;
        if object.shape && object.shape.has_attributes {
            found_enumerable_attribute, enumerable_attribute_value := lookup_property(vm, object, make_attr_name("attr_enumerable_", tprint("%", it_index)));
            if found_enumerable_attribute && enumerable_attribute_value.type == .BOOLEAN && !enumerable_attribute_value.boolean continue;
        }

        entry := allocate_object(vm);
        entry.kind      = .ARRAY;
        entry.prototype = vm.array_prototype;

        key_value := Value.{
            type = .STRING,
            s    = tprint("%", it_index),
        };

        array_add(*entry.elements, key_value);
        array_add(*entry.elements, it);

        array_add(*result.elements, .{ type = .ARRAY, object = entry });
    }

    if object.shape {
        for object.shape.property_names {
            if starts_with(it, "@@") || starts_with(it, "attr_") continue;
            if object.shape.has_accessors && (ends_with(it, "__getter__") || ends_with(it, "__setter__")) continue;
            if it == "cause" || it == "message" || it == "name" || it == "length" || it == "prototype" || it == "constructor" continue;

            if object.shape.has_attributes {
                found_enumerable_attribute, enumerable_attribute_value := lookup_property(vm, object, make_attr_name("attr_enumerable_", it));
                if found_enumerable_attribute && enumerable_attribute_value.type == .BOOLEAN && !enumerable_attribute_value.boolean continue;
            }

            if it_index >= object.fields.count continue;
            if object.fields[it_index].type == .EMPTY || object.fields[it_index].type == .UNDEFINED continue;

            entry := allocate_object(vm);
            entry.kind      = .ARRAY;
            entry.prototype = vm.array_prototype;

            key_value := Value.{
                type = .STRING,
                s    = it,
            };

            array_add(*entry.elements, key_value);
            array_add(*entry.elements, object.fields[it_index]);

            array_add(*result.elements, .{ type = .ARRAY, object = entry });
        }
    }

    return .{ type = .ARRAY, object = result };
}

object_assign :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count == 0 return .{ type = .UNDEFINED };

    target_value := arguments[0];

    if target_value.type != .OBJECT && target_value.type != .ARRAY return target_value;

    target_object := target_value.object;

    for 1..arguments.count - 1 {
        source_value := arguments[it];

        if source_value.type != .OBJECT && source_value.type != .ARRAY continue;

        source_object := source_value.object;

        if source_object.shape {
            for source_object.shape.property_names {
                if it_index < source_object.fields.count {
                    if source_object.fields[it_index].type != .UNDEFINED {
                        set_object_property(vm, target_object, it, source_object.fields[it_index]);
                    }
                }
            }
        }

        for source_object.elements {
            if it.type != .UNDEFINED {
                key_string := tprint("%", it_index);
                set_object_property(vm, target_object, key_string, it);
            }
        }
    }

    return target_value;
}

object_get_prototype_of :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count == 0 return .{ type = .UNDEFINED };

    target_value := arguments[0];

    target_object: *Gc_Object;
    if target_value.type == {
        case .OBJECT;          target_object = target_value.object;
        case .ARRAY;           target_object = target_value.object;
        case .FUNCTION;        target_object = target_value.object;
        case .NATIVE_FUNCTION; target_object = target_value.object;
        case .GENERATOR;       target_object = target_value.generator_object;
    }
    if !target_object return .{ type = .UNDEFINED };

    prototype := target_object.prototype;

    if !prototype return .{ type = .NULL };

    if prototype.realm {
        for global_value: prototype.realm.globals {
            if (global_value.type == .NATIVE_FUNCTION || global_value.type == .FUNCTION) && global_value.object == prototype {
                return global_value;
            }
        }
    }

    return .{ type = .OBJECT, object = prototype };
}

object_define_property :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count < 3 return .{ type = .UNDEFINED };

    target_value := arguments[0];

    if (target_value.type != .OBJECT && target_value.type != .ARRAY && target_value.type != .FUNCTION && target_value.type != .NATIVE_FUNCTION) || !target_value.object return target_value;

    name             := value_to_property_key(vm, arguments[1]);
    if vm.has_exception return .{};
    descriptor_value := arguments[2];

    if (descriptor_value.type == .OBJECT || descriptor_value.type == .ARRAY) && descriptor_value.object {
        found, value := lookup_property(vm, descriptor_value.object, "value");
        found_get, get_value := lookup_property(vm, descriptor_value.object, "get");
        found_set, set_value := lookup_property(vm, descriptor_value.object, "set");
        found_enumerable, enumerable_value := lookup_property(vm, descriptor_value.object, "enumerable");
        found_writable, writable_value := lookup_property(vm, descriptor_value.object, "writable");
        found_configurable, configurable_value := lookup_property(vm, descriptor_value.object, "configurable");

        if target_value.object.kind == .GLOBAL_PROXY || (target_value.object.shape && target_value.object.shape.has_attributes) {
            existing_configurable := true;
            existing_enumerable := true;
            existing_writable := true;
            should_validate := false;

            if target_value.object.kind == .GLOBAL_PROXY {
                if global_has_own_property(vm, target_value.object, name) {
                    existing_writable, existing_enumerable, existing_configurable = get_global_property_attributes(vm, target_value.object, name);
                    should_validate = !existing_configurable;
                }
            } else {
                found_existing_configurable, existing_configurable_value := lookup_property(vm, target_value.object, make_attr_name("attr_configurable_", name));
                if found_existing_configurable && existing_configurable_value.type == .BOOLEAN && !existing_configurable_value.boolean {
                    existing_configurable = false;
                    should_validate = true;
                    found_existing_enumerable, existing_enumerable_value := lookup_property(vm, target_value.object, make_attr_name("attr_enumerable_", name));
                    if found_existing_enumerable && existing_enumerable_value.type == .BOOLEAN {
                        existing_enumerable = existing_enumerable_value.boolean;
                    }
                    found_existing_writable, existing_writable_value := lookup_property(vm, target_value.object, make_attr_name("attr_writable_", name));
                    if found_existing_writable && existing_writable_value.type == .BOOLEAN {
                        existing_writable = existing_writable_value.boolean;
                    }
                }
            }

            if should_validate {
                if found_configurable && is_truthy(configurable_value) {
                    throw_exception(vm, tprint("TypeError: Cannot redefine non-configurable property '%'", name));
                    return .{};
                }

                if found_enumerable {
                    if is_truthy(enumerable_value) != existing_enumerable {
                        throw_exception(vm, tprint("TypeError: Cannot redefine non-configurable property '%'", name));
                        return .{};
                    }
                }

                has_existing_accessor := false;
                if target_value.object.shape && target_value.object.shape.has_accessors {
                    _, found_getter := shape_lookup_property(target_value.object.shape, tprint("%__getter__", name), -1);
                    _, found_setter := shape_lookup_property(target_value.object.shape, tprint("%__setter__", name), -1);
                    has_existing_accessor = found_getter || found_setter;
                }

                if has_existing_accessor {
                    if found || found_writable {
                        throw_exception(vm, tprint("TypeError: Cannot redefine non-configurable property '%'", name));
                        return .{};
                    }
                } else {
                    if found_get || found_set {
                        throw_exception(vm, tprint("TypeError: Cannot redefine non-configurable property '%'", name));
                        return .{};
                    }
                    if !existing_writable {
                        if found_writable && is_truthy(writable_value) {
                            throw_exception(vm, tprint("TypeError: Cannot redefine non-configurable property '%'", name));
                            return .{};
                        }
                        if found {
                            found_current, current_value := lookup_property(vm, target_value.object, name);
                            if found_current && !values_strict_equal(current_value, value) {
                                throw_exception(vm, tprint("TypeError: Cannot redefine non-configurable property '%'", name));
                                return .{};
                            }
                        }
                    }
                }
            }
        }

        if found_get set_own_property(vm, target_value.object, tprint("%__getter__", name), get_value);
        if found_set set_own_property(vm, target_value.object, tprint("%__setter__", name), set_value);

        if found_get || found_set {
            name_copy := name;
            parsed_index, is_number := parse_int(*name_copy);
            if is_number && parsed_index >= 0 {
                if parsed_index < target_value.object.elements.count {
                    target_value.object.elements[parsed_index] = .{ type = .EMPTY };
                }
                if target_value.object.mapped_registers_data && parsed_index < target_value.object.mapped_parameter_count {
                    if parsed_index == 0 && target_value.object.mapped_parameter_count == 1 {
                        target_value.object.mapped_registers_data = null;
                        target_value.object.mapped_parameter_count = 0;
                    }
                }
            }
        }

        if found {
            set_own_property(vm, target_value.object, name, value);
        } else if !found_get && !found_set {
            if !has_property(vm, target_value.object, name) {
                set_own_property(vm, target_value.object, name, Value.{ type = .UNDEFINED });
            }
        }

        if found_enumerable {
            is_enumerable := is_truthy(enumerable_value);
            set_own_property(vm, target_value.object, make_attr_name("attr_enumerable_", name), Value.{ type = .BOOLEAN, boolean = is_enumerable });
        }

        if found_writable {
            is_writable := is_truthy(writable_value);
            set_own_property(vm, target_value.object, make_attr_name("attr_writable_", name), Value.{ type = .BOOLEAN, boolean = is_writable });
            if !is_writable {
                name_copy := name;
                parsed_index, is_number := parse_int(*name_copy);
                if is_number && parsed_index >= 0 {
                    if target_value.object.mapped_registers_data && parsed_index < target_value.object.mapped_parameter_count {
                        if parsed_index == 0 && target_value.object.mapped_parameter_count == 1 {
                            target_value.object.mapped_registers_data = null;
                            target_value.object.mapped_parameter_count = 0;
                        }
                    }
                }
            }
        }

        if found_configurable {
            is_configurable := is_truthy(configurable_value);
            set_own_property(vm, target_value.object, make_attr_name("attr_configurable_", name), Value.{ type = .BOOLEAN, boolean = is_configurable });
        }
    }

    return target_value;
}

object_get_own_property_descriptor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count < 2 return .{ type = .UNDEFINED };

    target_value := arguments[0];

    if (target_value.type != .OBJECT && target_value.type != .ARRAY && target_value.type != .FUNCTION && target_value.type != .NATIVE_FUNCTION) || !target_value.object return .{ type = .UNDEFINED };

    name := value_to_property_key(vm, arguments[1]);
    if vm.has_exception return .{ type = .UNDEFINED };
    object := target_value.object;

    has_property := false;
    property_value: Value;

    if object.shape {
        offset_pointer := table_find_pointer(*object.shape.property_offsets, name);

        if offset_pointer && offset_pointer.* < object.fields.count && object.fields[offset_pointer.*].type != .EMPTY {
            has_property   = true;
            property_value = object.fields[offset_pointer.*];
        }
    }

    has_getter := false;
    has_setter := false;
    getter_value: Value;
    setter_value: Value;

    if object.shape && object.shape.has_accessors {
        getter_name := tprint("%__getter__", name);
        offset_pointer := table_find_pointer(*object.shape.property_offsets, getter_name);
        if offset_pointer && offset_pointer.* < object.fields.count && object.fields[offset_pointer.*].type != .EMPTY {
            has_getter = true;
            getter_value = object.fields[offset_pointer.*];
        }

        setter_name := tprint("%__setter__", name);
        offset_pointer_setter := table_find_pointer(*object.shape.property_offsets, setter_name);
        if offset_pointer_setter && offset_pointer_setter.* < object.fields.count && object.fields[offset_pointer_setter.*].type != .EMPTY {
            has_setter = true;
            setter_value = object.fields[offset_pointer_setter.*];
        }
    }

    if has_getter || has_setter {
        descriptor := allocate_object(vm);
        set_object_property(vm, descriptor, "get",          ifx has_getter then getter_value else .{ type = .UNDEFINED });
        set_object_property(vm, descriptor, "set",          ifx has_setter then setter_value else .{ type = .UNDEFINED });

        enumerable   := false;
        configurable := true;

        if object.shape && object.shape.has_attributes {
            found_enumerable_attribute, enumerable_attribute_value := lookup_property(vm, object, make_attr_name("attr_enumerable_", name));
            if found_enumerable_attribute && enumerable_attribute_value.type == .BOOLEAN {
                enumerable = enumerable_attribute_value.boolean;
            }

            found_configurable_attribute, configurable_attribute_value := lookup_property(vm, object, make_attr_name("attr_configurable_", name));
            if found_configurable_attribute && configurable_attribute_value.type == .BOOLEAN {
                configurable = configurable_attribute_value.boolean;
            }
        }

        set_object_property(vm, descriptor, "enumerable",   .{ type = .BOOLEAN, boolean = enumerable });
        set_object_property(vm, descriptor, "configurable", .{ type = .BOOLEAN, boolean = configurable });
        return .{ type = .OBJECT, object = descriptor };
    }

    if !has_property {
        parsed_index, success := string_to_int(name);

        if success && parsed_index >= 0 && parsed_index < object.elements.count && object.elements[parsed_index].type != .EMPTY {
            has_property   = true;
            property_value = object.elements[parsed_index];
        } else if object.kind == .ARRAY && name == "length" {
            has_property = true;
            property_value = .{ type = .NUMBER, number = cast(float64) object.elements.count };
        } else if is_typed_array(object.kind) && name == "length" {
            has_property = true;
            property_value = .{ type = .NUMBER, number = cast(float64) get_typed_array_length(object) };
        } else if object.kind == .GLOBAL_PROXY {
            found_global, global_index := get_global_index(vm, name);
            target_realm := ifx object.realm then object.realm else vm.current_realm;
            if found_global && target_realm.globals[global_index].type != .EMPTY {
                has_property = true;
                property_value = target_realm.globals[global_index];
            }
        }
    }

    if has_property {
        descriptor := allocate_object(vm);

        enumerable := true;
        configurable := true;
        writable := true;

        if object.kind == .GLOBAL_PROXY {
            writable, enumerable, configurable = get_global_property_attributes(vm, object, name);
        } else {
            if name == "cause" || name == "message" || name == "name" || name == "length" || name == "prototype" || name == "constructor" || starts_with(name, "@@") {
                enumerable = false;
            }

            if ((object.kind == .ARRAY || is_typed_array(object.kind)) && name == "length") || ((target_value.type == .FUNCTION || target_value.type == .NATIVE_FUNCTION) && name == "prototype") {
                configurable = false;
            }

            if (target_value.type == .FUNCTION || target_value.type == .NATIVE_FUNCTION) && (name == "length" || name == "name") {
                writable = false;
            }
            if (target_value.type == .NATIVE_FUNCTION && name == "prototype") || name == "@@Symbol.toStringTag" || ((object == vm.async_generator_prototype || object == vm.generator_prototype) && name == "constructor") {
                writable = false;
            }

            if object.shape && object.shape.has_attributes {
                found_enumerable_attribute, enumerable_attribute_value := lookup_property(vm, object, make_attr_name("attr_enumerable_", name));
                if found_enumerable_attribute && enumerable_attribute_value.type == .BOOLEAN {
                    enumerable = enumerable_attribute_value.boolean;
                }

                found_writable_attribute, writable_attribute_value := lookup_property(vm, object, make_attr_name("attr_writable_", name));
                if found_writable_attribute && writable_attribute_value.type == .BOOLEAN {
                    writable = writable_attribute_value.boolean;
                }

                found_configurable_attribute, configurable_attribute_value := lookup_property(vm, object, make_attr_name("attr_configurable_", name));
                if found_configurable_attribute && configurable_attribute_value.type == .BOOLEAN {
                    configurable = configurable_attribute_value.boolean;
                }
            }
        }

        set_object_property(vm, descriptor, "value",        property_value);
        set_object_property(vm, descriptor, "writable",     .{ type = .BOOLEAN, boolean = writable });
        set_object_property(vm, descriptor, "enumerable",   .{ type = .BOOLEAN, boolean = enumerable });
        set_object_property(vm, descriptor, "configurable", .{ type = .BOOLEAN, boolean = configurable });

        return .{ type = .OBJECT, object = descriptor };
    }

    return .{ type = .UNDEFINED };
}

object_create :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count == 0 return .{ type = .UNDEFINED };

    prototype_value := arguments[0];

    object := allocate_object(vm);

    if prototype_value.type == .OBJECT || prototype_value.type == .ARRAY {
        object.prototype = prototype_value.object;
    } else if prototype_value.type == .NULL {
        object.prototype = null;
    } else {
        return .{ type = .UNDEFINED };
    }

    return .{ type = .OBJECT, object = object };
}

object_freeze :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count > 0 return arguments[0];
    return .{ type = .UNDEFINED };
}

object_seal :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count > 0 return arguments[0];
    return .{ type = .UNDEFINED };
}

object_is_extensible :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count == 0 return .{ type = .BOOLEAN, boolean = false };
    argument := arguments[0];
    if (argument.type == .OBJECT || argument.type == .ARRAY || argument.type == .FUNCTION || argument.type == .NATIVE_FUNCTION) && argument.object {
        return .{ type = .BOOLEAN, boolean = !argument.object.is_non_extensible };
    }
    return .{ type = .BOOLEAN, boolean = false };
}

object_prevent_extensions :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count == 0 return .{ type = .UNDEFINED };
    argument := arguments[0];
    if (argument.type == .OBJECT || argument.type == .ARRAY || argument.type == .FUNCTION || argument.type == .NATIVE_FUNCTION) && argument.object {
        argument.object.is_non_extensible = true;
    }
    return argument;
}

object_is :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count < 2 return .{ type = .BOOLEAN, boolean = arguments.count == 0 };
    first_value := arguments[0];
    second_value := arguments[1];

    if first_value.type == .NUMBER && second_value.type == .NUMBER {
        if isnan(first_value.number) && isnan(second_value.number) return .{ type = .BOOLEAN, boolean = true };
        if first_value.number == 0.0 && second_value.number == 0.0 {
            first_bits := cast(*u64)(*first_value.number);
            second_bits := cast(*u64)(*second_value.number);
            return .{ type = .BOOLEAN, boolean = first_bits.* == second_bits.* };
        }
        return .{ type = .BOOLEAN, boolean = first_value.number == second_value.number };
    }

    return .{ type = .BOOLEAN, boolean = values_strict_equal(first_value, second_value) };
}

object_has_own_property :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if (this.type != .OBJECT && this.type != .ARRAY && this.type != .FUNCTION && this.type != .NATIVE_FUNCTION) || !this.object return .{ type = .BOOLEAN, boolean = false };
    if arguments.count == 0 return .{ type = .BOOLEAN, boolean = false };

    name := value_to_property_key(vm, arguments[0]);
    if vm.has_exception return .{ type = .BOOLEAN, boolean = false };
    object := this.object;

    if object.shape {
        offset_pointer := table_find_pointer(*object.shape.property_offsets, name);

        if offset_pointer && offset_pointer.* < object.fields.count && object.fields[offset_pointer.*].type != .EMPTY {
            return .{ type = .BOOLEAN, boolean = true };
        }
    }

    parsed_index, success := string_to_int(name);
    if success && parsed_index >= 0 && parsed_index < object.elements.count && object.elements[parsed_index].type != .EMPTY {
        return .{ type = .BOOLEAN, boolean = true };
    }
    if object.kind == .ARRAY && name == "length" return .{ type = .BOOLEAN, boolean = true };
    if is_typed_array(object.kind) && name == "length" return .{ type = .BOOLEAN, boolean = true };

    if object.kind == .GLOBAL_PROXY {
        found_global, global_index := get_global_index(vm, name);
        target_realm := ifx object.realm then object.realm else vm.current_realm;
        if found_global && target_realm.globals[global_index].type != .EMPTY {
            return .{ type = .BOOLEAN, boolean = true };
        }
    }

    return .{ type = .BOOLEAN, boolean = false };
}

is_error_object :: (vm: *Vm, object: *Gc_Object) -> bool {
    if !object return false;
    if object.kind == .ERROR return true;
    current := object;
    while current {
        if current == vm.error_prototype return true;
        current = current.prototype;
    }
    return false;
}

object_to_locale_string :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .UNDEFINED {
        throw_exception(vm, "TypeError: Cannot convert undefined to object");
        return .{};
    }
    if this.type == .NULL {
        throw_exception(vm, "TypeError: Cannot convert null to object");
        return .{};
    }

    target_object: *Gc_Object;
    if this.type == {
        case .OBJECT;          target_object = this.object;
        case .ARRAY;           target_object = this.object;
        case .FUNCTION;        target_object = this.object;
        case .NATIVE_FUNCTION; target_object = this.object;
        case .GENERATOR;       target_object = this.generator_object;
        case .NUMBER;          target_object = vm.number_prototype;
        case .BOOLEAN;         target_object = vm.boolean_prototype;
        case .STRING;          target_object = vm.string_prototype;
        case .BIGINT;          target_object = vm.bigint_prototype;
        case .SYMBOL;          target_object = vm.symbol_prototype;
    }

    if !target_object {
        throw_exception(vm, "TypeError: Cannot convert to object");
        return .{};
    }

    found, to_string_function := lookup_property(vm, target_object, "toString", has_receiver = true, receiver = this);
    if vm.has_exception return .{};
    if !found || (to_string_function.type != .FUNCTION && to_string_function.type != .NATIVE_FUNCTION && !(to_string_function.type == .OBJECT && to_string_function.object && to_string_function.object.kind == .PROXY)) {
        throw_exception(vm, "TypeError: toString is not a function");
        return .{};
    }

    return call_value(vm, this, to_string_function, .[]);
}

object_value_of :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .UNDEFINED {
        throw_exception(vm, "TypeError: Cannot convert undefined to object");
        return .{};
    }
    if this.type == .NULL {
        throw_exception(vm, "TypeError: Cannot convert null to object");
        return .{};
    }

    if this.type == .OBJECT || this.type == .ARRAY || this.type == .FUNCTION || this.type == .NATIVE_FUNCTION || this.type == .GENERATOR {
        return this;
    }

    if this.type == .BOOLEAN {
        object := allocate_object(vm);
        object.kind = .BOOLEAN_WRAPPER;
        object.primitive_value = this;
        object.prototype = vm.boolean_prototype;
        return .{ type = .OBJECT, object = object };
    }
    if this.type == .NUMBER {
        object := allocate_object(vm);
        object.kind = .NUMBER_WRAPPER;
        object.primitive_value = this;
        object.prototype = vm.number_prototype;
        return .{ type = .OBJECT, object = object };
    }
    if this.type == .STRING {
        object := allocate_object(vm);
        object.kind = .STRING_WRAPPER;
        object.primitive_value = this;
        object.prototype = vm.string_prototype;
        return .{ type = .OBJECT, object = object };
    }
    if this.type == .BIGINT {
        object := allocate_object(vm);
        object.kind = .BIGINT_WRAPPER;
        object.primitive_value = this;
        object.prototype = vm.bigint_prototype;
        return .{ type = .OBJECT, object = object };
    }
    if this.type == .SYMBOL {
        object := allocate_object(vm);
        object.kind = .SYMBOL;
        object.primitive_value = this;
        object.prototype = vm.symbol_prototype;
        return .{ type = .OBJECT, object = object };
    }

    return this;
}

object_property_is_enumerable :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT && this.type != .ARRAY && this.type != .FUNCTION && this.type != .NATIVE_FUNCTION {
        return .{ type = .BOOLEAN, boolean = false };
    }

    name := value_to_property_key(vm, arguments[0]);
    if vm.has_exception return .{};

    target_object := this.object;
    if !target_object return .{ type = .BOOLEAN, boolean = false };

    found := false;
    if target_object.shape {
        for target_object.shape.property_names {
            if it == name {
                found = true;
                break;
            }
        }
    }

    if !found {
        parsed_index, success := string_to_int(name);
        if success && parsed_index >= 0 && parsed_index < target_object.elements.count && target_object.elements[parsed_index].type != .EMPTY {
            found = true;
        } else if is_typed_array(target_object.kind) {
            length := get_typed_array_length(target_object);
            if success && parsed_index >= 0 && parsed_index < length {
                found = true;
            }
        }
    }

    if target_object.kind == .GLOBAL_PROXY {
        found_global, global_index := get_global_index(vm, name);
        target_realm := ifx target_object.realm then target_object.realm else vm.current_realm;
        if found_global && target_realm.globals[global_index].type != .EMPTY {
            _, enumerable, _ := get_global_property_attributes(vm, target_object, name);
            return .{ type = .BOOLEAN, boolean = enumerable };
        }
        return .{ type = .BOOLEAN, boolean = false };
    }

    if !found return .{ type = .BOOLEAN, boolean = false };

    enumerable := true;
    if name == "cause" || name == "message" || name == "name" || name == "length" || name == "prototype" || name == "constructor" || starts_with(name, "@@") || target_object.kind == .GLOBAL_PROXY {
        enumerable = false;
    }

    found_enumerable_attribute, enumerable_attribute_value := lookup_property(vm, target_object, tprint("attr_enumerable_%", name));
    if found_enumerable_attribute && enumerable_attribute_value.type == .BOOLEAN {
        enumerable = enumerable_attribute_value.boolean;
    }

    return .{ type = .BOOLEAN, boolean = enumerable };
}

object_get_own_property_names :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    array_object := allocate_object(vm);
    array_object.kind = .ARRAY;
    array_object.prototype = vm.array_prototype;

    if arguments.count == 0 return .{ type = .OBJECT, object = array_object };

    argument := arguments[0];
    if argument.type != .OBJECT && argument.type != .ARRAY && argument.type != .FUNCTION && argument.type != .NATIVE_FUNCTION {
        return .{ type = .OBJECT, object = array_object };
    }

    target_object := argument.object;
    if !target_object return .{ type = .OBJECT, object = array_object };

    seen_names: Table(string, bool);
    seen_names.allocator = temp;

    for target_object.elements {
        if it.type != .UNDEFINED && it.type != .EMPTY {
            key := allocate_string(vm, tprint("%", it_index));
            array_add(*array_object.elements, Value.{ type = .STRING, s = key });
            table_add(*seen_names, key, true);
        }
    }

    if target_object.shape {
        for target_object.shape.property_names {
            if starts_with(it, "@@") || starts_with(it, "attr_") continue;
            property_name := it;
            if target_object.shape.has_accessors {
                if ends_with(it, "__getter__") {
                    property_name = slice(it, 0, it.count - 10);
                } else if ends_with(it, "__setter__") {
                    property_name = slice(it, 0, it.count - 10);
                }
            }
            if it_index < target_object.fields.count && target_object.fields[it_index].type != .EMPTY {
                if !table_contains(*seen_names, property_name) {
                    array_add(*array_object.elements, Value.{ type = .STRING, s = allocate_string(vm, property_name) });
                    table_add(*seen_names, property_name, true);
                }
            }
        }
    }

    set_object_property(vm, array_object, "length", .{ type = .NUMBER, number = cast(float64) array_object.elements.count });
    return .{ type = .OBJECT, object = array_object };
}

object_get_own_property_symbols :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    array_object := allocate_object(vm);
    array_object.kind = .ARRAY;
    array_object.prototype = vm.array_prototype;

    if arguments.count == 0 return .{ type = .OBJECT, object = array_object };

    argument := arguments[0];
    if argument.type != .OBJECT && argument.type != .ARRAY && argument.type != .FUNCTION && argument.type != .NATIVE_FUNCTION {
        return .{ type = .OBJECT, object = array_object };
    }

    target_object := argument.object;
    if !target_object return .{ type = .OBJECT, object = array_object };

    if target_object.shape {
        for target_object.shape.property_names {
            if starts_with(it, "@@") {
                if it_index < target_object.fields.count && target_object.fields[it_index].type != .EMPTY {
                    found, symbol_value := table_find(*vm.symbol_values_by_key, it);
                    if found {
                        array_add(*array_object.elements, symbol_value);
                    } else if starts_with(it, "@@Symbol.") {
                        symbol_name := slice(it, 9, it.count - 9);
                        found_symbol, symbol_value_2 := lookup_property(vm, vm.current_realm.globals[get_or_add_global_index(vm, "Symbol")].object, symbol_name);
                        if found_symbol array_add(*array_object.elements, symbol_value_2);
                    } else {
                        symbol_object := allocate_object(vm);
                        symbol_object.kind = .SYMBOL;
                        symbol_object.prototype = vm.symbol_prototype;
                        symbol_object.primitive_value = .{ type = .STRING, s = allocate_string(vm, it) };
                        symbol_value := Value.{ type = .SYMBOL, object = symbol_object, symbol_object = symbol_object };
                        array_add(*array_object.elements, symbol_value);
                    }
                }
            }
        }
    }

    set_object_property(vm, array_object, "length", .{ type = .NUMBER, number = cast(float64) array_object.elements.count });
    return .{ type = .OBJECT, object = array_object };
}
