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
    add_static_method(vm, object, "is",                       object_is);
}

object_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if is_new && (this.type == .FUNCTION || this.type == .NATIVE_FUNCTION || (this.type == .OBJECT && this.object && this.object.kind == .PROXY)) && this.object != vm.current_native_callee.object {
        ok, proto := get_prototype_from_constructor(vm, this, vm.object_prototype, "Object");
        if !ok return .{};
        object := allocate_object(vm);
        object.prototype = proto;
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

object_is_prototype_of :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count == 0 return .{ type = .BOOLEAN, boolean = false };

    arg := arguments[0];
    arg_obj: *Gc_Object;
    if arg.type == {
        case .OBJECT;          arg_obj = arg.object;
        case .ARRAY;           arg_obj = arg.object;
        case .FUNCTION;        arg_obj = arg.object;
        case .NATIVE_FUNCTION; arg_obj = arg.object;
        case .GENERATOR;       arg_obj = arg.generator_object;
    }
    if !arg_obj return .{ type = .BOOLEAN, boolean = false };

    this_obj: *Gc_Object;
    if this.type == {
        case .OBJECT;          this_obj = this.object;
        case .ARRAY;           this_obj = this.object;
        case .FUNCTION;        this_obj = this.object;
        case .NATIVE_FUNCTION; this_obj = this.object;
        case .GENERATOR;       this_obj = this.generator_object;
    }
    if !this_obj return .{ type = .BOOLEAN, boolean = false };

    current := arg_obj.prototype;
    while current {
        if current == this_obj return .{ type = .BOOLEAN, boolean = true };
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

    for object.elements {
        if it.type == .UNDEFINED || it.type == .EMPTY continue;
        if object.shape && object.shape.has_attributes {
            found_enum_attr, enum_attr_val := lookup_property(vm, object, make_attr_name("attr_enumerable_", tprint("%", it_index)));
            if found_enum_attr && enum_attr_val.type == .BOOLEAN && !enum_attr_val.boolean continue;
        }
        value := Value.{
            type = .STRING,
            s    = tprint("%", it_index),
        };

        array_add(*result.elements, value);
    }

    if object.shape {
        for object.shape.property_names {
            if starts_with(it, "@@") || starts_with(it, "attr_") continue;
            if object.shape.has_accessors && (ends_with(it, "__getter__") || ends_with(it, "__setter__")) continue;
            if it == "cause" || it == "message" || it == "name" || it == "length" || it == "prototype" || it == "constructor" continue;

            if object.shape.has_attributes {
                found_enum_attr, enum_attr_val := lookup_property(vm, object, make_attr_name("attr_enumerable_", it));
                if found_enum_attr && enum_attr_val.type == .BOOLEAN && !enum_attr_val.boolean continue;
            }

            if it_index >= object.fields.count continue;
            if object.fields[it_index].type == .UNDEFINED continue;

            value := Value.{
                type = .STRING,
                s    = it,
            };

            array_add(*result.elements, value);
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
            found_enum_attr, enum_attr_val := lookup_property(vm, object, make_attr_name("attr_enumerable_", tprint("%", it_index)));
            if found_enum_attr && enum_attr_val.type == .BOOLEAN && !enum_attr_val.boolean continue;
        }
        array_add(*result.elements, it);
    }

    if object.shape {
        for object.shape.property_names {
            if starts_with(it, "@@") || starts_with(it, "attr_") continue;
            if object.shape.has_accessors && (ends_with(it, "__getter__") || ends_with(it, "__setter__")) continue;
            if it == "cause" || it == "message" || it == "name" || it == "length" || it == "prototype" || it == "constructor" continue;

            if object.shape.has_attributes {
                found_enum_attr, enum_attr_val := lookup_property(vm, object, make_attr_name("attr_enumerable_", it));
                if found_enum_attr && enum_attr_val.type == .BOOLEAN && !enum_attr_val.boolean continue;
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
            found_enum_attr, enum_attr_val := lookup_property(vm, object, make_attr_name("attr_enumerable_", tprint("%", it_index)));
            if found_enum_attr && enum_attr_val.type == .BOOLEAN && !enum_attr_val.boolean continue;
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
                found_enum_attr, enum_attr_val := lookup_property(vm, object, make_attr_name("attr_enumerable_", it));
                if found_enum_attr && enum_attr_val.type == .BOOLEAN && !enum_attr_val.boolean continue;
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

    target_obj: *Gc_Object;
    if target_value.type == {
        case .OBJECT;          target_obj = target_value.object;
        case .ARRAY;           target_obj = target_value.object;
        case .FUNCTION;        target_obj = target_value.object;
        case .NATIVE_FUNCTION; target_obj = target_value.object;
        case .GENERATOR;       target_obj = target_value.generator_object;
    }
    if !target_obj return .{ type = .UNDEFINED };

    prototype := target_obj.prototype;

    if !prototype return .{ type = .NULL };

    if prototype.realm {
        for g: prototype.realm.globals {
            if (g.type == .NATIVE_FUNCTION || g.type == .FUNCTION) && g.object == prototype {
                return g;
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
        found_enum, enum_value := lookup_property(vm, descriptor_value.object, "enumerable");
        found_writ, writ_value := lookup_property(vm, descriptor_value.object, "writable");
        found_config, config_value := lookup_property(vm, descriptor_value.object, "configurable");

        // Validate non-configurable redefinition
        if target_value.object.shape && target_value.object.shape.has_attributes {
            found_existing_config, existing_config_val := lookup_property(vm, target_value.object, make_attr_name("attr_configurable_", name));
            if found_existing_config && existing_config_val.type == .BOOLEAN && !existing_config_val.boolean {
                if found_config && is_truthy(config_value) {
                    throw_exception(vm, tprint("TypeError: Cannot redefine non-configurable property '%'", name));
                    return .{};
                }

                if found_enum {
                    found_existing_enum, existing_enum_val := lookup_property(vm, target_value.object, make_attr_name("attr_enumerable_", name));
                    existing_enum := ifx found_existing_enum && existing_enum_val.type == .BOOLEAN then existing_enum_val.boolean else true;
                    if is_truthy(enum_value) != existing_enum {
                        throw_exception(vm, tprint("TypeError: Cannot redefine non-configurable property '%'", name));
                        return .{};
                    }
                }

                has_existing_accessor := false;
                if target_value.object.shape.has_accessors {
                    _, found_g := shape_lookup_property(target_value.object.shape, tprint("%__getter__", name), -1);
                    _, found_s := shape_lookup_property(target_value.object.shape, tprint("%__setter__", name), -1);
                    has_existing_accessor = found_g || found_s;
                }

                if has_existing_accessor {
                    if found || found_writ {
                        throw_exception(vm, tprint("TypeError: Cannot redefine non-configurable property '%'", name));
                        return .{};
                    }
                } else {
                    if found_get || found_set {
                        throw_exception(vm, tprint("TypeError: Cannot redefine non-configurable property '%'", name));
                        return .{};
                    }
                    found_existing_writ, existing_writ_val := lookup_property(vm, target_value.object, make_attr_name("attr_writable_", name));
                    existing_writ := ifx found_existing_writ && existing_writ_val.type == .BOOLEAN then existing_writ_val.boolean else true;
                    if !existing_writ {
                        if found_writ && is_truthy(writ_value) {
                            throw_exception(vm, tprint("TypeError: Cannot redefine non-configurable property '%'", name));
                            return .{};
                        }
                        if found {
                            found_curr, curr_val := lookup_property(vm, target_value.object, name);
                            if found_curr && !values_strict_equal(curr_val, value) {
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
            parsed_idx, is_num := parse_int(*name_copy);
            if is_num && parsed_idx >= 0 {
                if parsed_idx < target_value.object.elements.count {
                    target_value.object.elements[parsed_idx] = .{ type = .EMPTY };
                }
                if target_value.object.mapped_registers_data && parsed_idx < target_value.object.mapped_parameter_count {
                    if parsed_idx == 0 && target_value.object.mapped_parameter_count == 1 {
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

        if found_enum {
            is_enum := is_truthy(enum_value);
            set_own_property(vm, target_value.object, make_attr_name("attr_enumerable_", name), Value.{ type = .BOOLEAN, boolean = is_enum });
        }

        if found_writ {
            is_writ := is_truthy(writ_value);
            set_own_property(vm, target_value.object, make_attr_name("attr_writable_", name), Value.{ type = .BOOLEAN, boolean = is_writ });
            if !is_writ {
                name_copy := name;
                parsed_idx, is_num := parse_int(*name_copy);
                if is_num && parsed_idx >= 0 {
                    if target_value.object.mapped_registers_data && parsed_idx < target_value.object.mapped_parameter_count {
                        if parsed_idx == 0 && target_value.object.mapped_parameter_count == 1 {
                            target_value.object.mapped_registers_data = null;
                            target_value.object.mapped_parameter_count = 0;
                        }
                    }
                }
            }
        }

        if found_config {
            is_config := is_truthy(config_value);
            set_own_property(vm, target_value.object, make_attr_name("attr_configurable_", name), Value.{ type = .BOOLEAN, boolean = is_config });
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
    getter_val: Value;
    setter_val: Value;

    if object.shape && object.shape.has_accessors {
        getter_name := tprint("%__getter__", name);
        offset_pointer := table_find_pointer(*object.shape.property_offsets, getter_name);
        if offset_pointer && offset_pointer.* < object.fields.count && object.fields[offset_pointer.*].type != .EMPTY {
            has_getter = true;
            getter_val = object.fields[offset_pointer.*];
        }

        setter_name := tprint("%__setter__", name);
        offset_pointer_s := table_find_pointer(*object.shape.property_offsets, setter_name);
        if offset_pointer_s && offset_pointer_s.* < object.fields.count && object.fields[offset_pointer_s.*].type != .EMPTY {
            has_setter = true;
            setter_val = object.fields[offset_pointer_s.*];
        }
    }

    if has_getter || has_setter {
        descriptor := allocate_object(vm);
        set_object_property(vm, descriptor, "get",          ifx has_getter then getter_val else .{ type = .UNDEFINED });
        set_object_property(vm, descriptor, "set",          ifx has_setter then setter_val else .{ type = .UNDEFINED });

        enumerable   := false;
        configurable := true;

        if object.shape && object.shape.has_attributes {
            found_enum_attr, enum_attr_val := lookup_property(vm, object, make_attr_name("attr_enumerable_", name));
            if found_enum_attr && enum_attr_val.type == .BOOLEAN {
                enumerable = enum_attr_val.boolean;
            }

            found_config_attr, config_attr_val := lookup_property(vm, object, make_attr_name("attr_configurable_", name));
            if found_config_attr && config_attr_val.type == .BOOLEAN {
                configurable = config_attr_val.boolean;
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
            found_global, global_idx := get_global_index(vm, name);
            target_realm := ifx object.realm then object.realm else vm.current_realm;
            if found_global && target_realm.globals[global_idx].type != .EMPTY {
                has_property = true;
                property_value = target_realm.globals[global_idx];
            }
        }
    }

    if has_property {
        descriptor := allocate_object(vm);

        enumerable := true;
        configurable := true;
        writable := true;

        if name == "cause" || name == "message" || name == "name" || name == "length" || name == "prototype" || name == "constructor" || starts_with(name, "@@") {
            enumerable = false;
        }
        if object.kind == .GLOBAL_PROXY {
            enumerable = false; // Built-ins are non-enumerable on global object
            if name == "Infinity" || name == "NaN" || name == "undefined" {
                writable = false;
                configurable = false;
            }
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
            found_enum_attr, enum_attr_val := lookup_property(vm, object, make_attr_name("attr_enumerable_", name));
            if found_enum_attr && enum_attr_val.type == .BOOLEAN {
                enumerable = enum_attr_val.boolean;
            }

            found_writ_attr, writ_attr_val := lookup_property(vm, object, make_attr_name("attr_writable_", name));
            if found_writ_attr && writ_attr_val.type == .BOOLEAN {
                writable = writ_attr_val.boolean;
            }

            found_config_attr, config_attr_val := lookup_property(vm, object, make_attr_name("attr_configurable_", name));
            if found_config_attr && config_attr_val.type == .BOOLEAN {
                configurable = config_attr_val.boolean;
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
    arg := arguments[0];
    if arg.type == .OBJECT || arg.type == .ARRAY || arg.type == .FUNCTION || arg.type == .NATIVE_FUNCTION {
        return .{ type = .BOOLEAN, boolean = true };
    }
    return .{ type = .BOOLEAN, boolean = false };
}

object_is :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count < 2 return .{ type = .BOOLEAN, boolean = arguments.count == 0 };
    a := arguments[0];
    b := arguments[1];

    if a.type == .NUMBER && b.type == .NUMBER {
        if isnan(a.number) && isnan(b.number) return .{ type = .BOOLEAN, boolean = true };
        if a.number == 0.0 && b.number == 0.0 {
            a_bits := cast(*u64)(*a.number);
            b_bits := cast(*u64)(*b.number);
            return .{ type = .BOOLEAN, boolean = a_bits.* == b_bits.* };
        }
        return .{ type = .BOOLEAN, boolean = a.number == b.number };
    }

    return .{ type = .BOOLEAN, boolean = values_strict_equal(a, b) };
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
        found_global, global_idx := get_global_index(vm, name);
        target_realm := ifx object.realm then object.realm else vm.current_realm;
        if found_global && target_realm.globals[global_idx].type != .EMPTY {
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

object_to_string :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .UNDEFINED return .{ type = .STRING, s = "[object Undefined]" };
    if this.type == .NULL      return .{ type = .STRING, s = "[object Null]" };

    obj: *Gc_Object;
    builtin_tag := "Object";

    ok, is_arr := is_array_value(vm, this);
    if !ok return .{};

    if is_arr {
        builtin_tag = "Array";
        if this.type == .OBJECT || this.type == .ARRAY obj = this.object;
    } else if this.type == .NUMBER {
        builtin_tag = "Number";
    } else if this.type == .STRING {
        builtin_tag = "String";
    } else if this.type == .BOOLEAN {
        builtin_tag = "Boolean";
    } else if this.type == .FUNCTION || this.type == .NATIVE_FUNCTION {
        builtin_tag = "Function";
        obj = this.object;
    } else if this.type == .GENERATOR {
        builtin_tag = "Generator";
        obj = this.generator_object;
    } else if this.type == .SYMBOL {
        builtin_tag = "Symbol";
    } else if this.type == .BIGINT {
        builtin_tag = "BigInt";
    } else if this.type == .OBJECT && this.object {
        obj = this.object;
        kind := obj.kind;
        if kind == .DATE || obj == vm.date_prototype                                     builtin_tag = "Date";
        else if kind == .REGEXP || obj == vm.regexp_prototype                           builtin_tag = "RegExp";
        else if kind == .BOOLEAN_WRAPPER || obj == vm.boolean_prototype                 builtin_tag = "Boolean";
        else if kind == .NUMBER_WRAPPER || obj == vm.number_prototype                   builtin_tag = "Number";
        else if kind == .STRING_WRAPPER || obj == vm.string_prototype                   builtin_tag = "String";
        else if kind == .BIGINT_WRAPPER || obj == vm.bigint_prototype                   builtin_tag = "BigInt";
        else if is_error_object(vm, obj) || obj == vm.error_prototype                   builtin_tag = "Error";
        else if kind == .PROMISE                                                        builtin_tag = "Promise";
        else if kind == .MAP || obj == vm.map_prototype                                 builtin_tag = "Map";
        else if kind == .SET || obj == vm.set_prototype                                 builtin_tag = "Set";
        else if kind == .WEAK_MAP || obj == vm.weak_map_prototype                       builtin_tag = "WeakMap";
        else if kind == .WEAK_SET || obj == vm.weak_set_prototype                       builtin_tag = "WeakSet";
        else if kind == .MAP_ITERATOR                                                   builtin_tag = "Map Iterator";
        else if kind == .SET_ITERATOR                                                   builtin_tag = "Set Iterator";
    }

    if obj {
        found_tag, tag_val := lookup_property(vm, obj, "@@Symbol.toStringTag");
        if vm.has_exception return .{};
        if found_tag && tag_val.type == .STRING {
            return .{ type = .STRING, s = allocate_string(vm, tprint("[object %]", tag_val.s)) };
        }
    }

    return .{ type = .STRING, s = allocate_string(vm, tprint("[object %]", builtin_tag)) };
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

    target_obj: *Gc_Object;
    if this.type == {
        case .OBJECT;          target_obj = this.object;
        case .ARRAY;           target_obj = this.object;
        case .FUNCTION;        target_obj = this.object;
        case .NATIVE_FUNCTION; target_obj = this.object;
        case .GENERATOR;       target_obj = this.generator_object;
        case .NUMBER;          target_obj = vm.number_prototype;
        case .BOOLEAN;         target_obj = vm.boolean_prototype;
        case .STRING;          target_obj = vm.string_prototype;
        case .BIGINT;          target_obj = vm.bigint_prototype;
        case .SYMBOL;          target_obj = vm.symbol_prototype;
    }

    if !target_obj {
        throw_exception(vm, "TypeError: Cannot convert to object");
        return .{};
    }

    found, to_string_fn := lookup_property(vm, target_obj, "toString", has_receiver = true, receiver = this);
    if vm.has_exception return .{};
    if !found || (to_string_fn.type != .FUNCTION && to_string_fn.type != .NATIVE_FUNCTION && !(to_string_fn.type == .OBJECT && to_string_fn.object && to_string_fn.object.kind == .PROXY)) {
        throw_exception(vm, "TypeError: toString is not a function");
        return .{};
    }

    return call_value(vm, this, to_string_fn, .[]);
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
        obj := allocate_object(vm);
        obj.kind = .BOOLEAN_WRAPPER;
        obj.primitive_value = this;
        obj.prototype = vm.boolean_prototype;
        return .{ type = .OBJECT, object = obj };
    }
    if this.type == .NUMBER {
        obj := allocate_object(vm);
        obj.kind = .NUMBER_WRAPPER;
        obj.primitive_value = this;
        obj.prototype = vm.number_prototype;
        return .{ type = .OBJECT, object = obj };
    }
    if this.type == .STRING {
        obj := allocate_object(vm);
        obj.kind = .STRING_WRAPPER;
        obj.primitive_value = this;
        obj.prototype = vm.string_prototype;
        return .{ type = .OBJECT, object = obj };
    }
    if this.type == .BIGINT {
        obj := allocate_object(vm);
        obj.kind = .BIGINT_WRAPPER;
        obj.primitive_value = this;
        obj.prototype = vm.bigint_prototype;
        return .{ type = .OBJECT, object = obj };
    }
    if this.type == .SYMBOL {
        obj := allocate_object(vm);
        obj.kind = .SYMBOL;
        obj.primitive_value = this;
        obj.prototype = vm.symbol_prototype;
        return .{ type = .OBJECT, object = obj };
    }

    return this;
}

object_property_is_enumerable :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT && this.type != .ARRAY && this.type != .FUNCTION && this.type != .NATIVE_FUNCTION {
        return .{ type = .BOOLEAN, boolean = false };
    }

    name := value_to_property_key(vm, arguments[0]);
    if vm.has_exception return .{};

    obj := this.object;
    if !obj return .{ type = .BOOLEAN, boolean = false };

    found := false;
    if obj.shape {
        for obj.shape.property_names {
            if it == name {
                found = true;
                break;
            }
        }
    }

    if !found {
        parsed_index, success := string_to_int(name);
        if success && parsed_index >= 0 && parsed_index < obj.elements.count && obj.elements[parsed_index].type != .EMPTY {
            found = true;
        } else if is_typed_array(obj.kind) {
            len := get_typed_array_length(obj);
            if success && parsed_index >= 0 && parsed_index < len {
                found = true;
            }
        }
    }

    if obj.kind == .GLOBAL_PROXY {
        found_global, global_idx := get_global_index(vm, name);
        if found_global && vm.current_realm.globals[global_idx].type != .EMPTY {
            found = true;
        }
    }

    if !found return .{ type = .BOOLEAN, boolean = false };

    enumerable := true;
    if name == "cause" || name == "message" || name == "name" || name == "length" || name == "prototype" || name == "constructor" || starts_with(name, "@@") || obj.kind == .GLOBAL_PROXY {
        enumerable = false;
    }

    found_enum_attr, enum_attr_val := lookup_property(vm, obj, tprint("attr_enumerable_%", name));
    if found_enum_attr && enum_attr_val.type == .BOOLEAN {
        enumerable = enum_attr_val.boolean;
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
            prop_name := it;
            if target_object.shape.has_accessors {
                if ends_with(it, "__getter__") {
                    prop_name = slice(it, 0, it.count - 10);
                } else if ends_with(it, "__setter__") {
                    prop_name = slice(it, 0, it.count - 10);
                }
            }
            if it_index < target_object.fields.count && target_object.fields[it_index].type != .EMPTY {
                if !table_contains(*seen_names, prop_name) {
                    array_add(*array_object.elements, Value.{ type = .STRING, s = allocate_string(vm, prop_name) });
                    table_add(*seen_names, prop_name, true);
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
                    found, sym_val := table_find(*vm.symbol_values_by_key, it);
                    if found {
                        array_add(*array_object.elements, sym_val);
                    } else if starts_with(it, "@@Symbol.") {
                        symbol_name := slice(it, 9, it.count - 9);
                        found_sym, sym_val2 := lookup_property(vm, vm.current_realm.globals[get_or_add_global_index(vm, "Symbol")].object, symbol_name);
                        if found_sym array_add(*array_object.elements, sym_val2);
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