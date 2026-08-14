init_vm_temporal :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "Temporal");
    if !object return;

    create_temporal_constructor :: (vm: *Vm, name: string) -> Value {
        obj := allocate_object(vm);
        obj.prototype = vm.function_prototype;
        set_object_property(vm, obj, "name", .{ type = .STRING, s = name });
        set_object_property(vm, obj, "length", .{ type = .NUMBER, number = 0 });
        proto := allocate_object(vm);
        proto.prototype = vm.object_prototype;
        set_object_property(vm, obj, "prototype", .{ type = .OBJECT, object = proto });
        set_object_property(vm, proto, "constructor", .{ type = .OBJECT, object = obj });
        return .{ type = .OBJECT, object = obj };
    }

    add_non_enumerable :: (vm: *Vm, object: *Gc_Object, name: string, value: Value) {
        add_static_property(vm, object, name, value);
        set_object_property(vm, object, tprint("attr_enumerable_%", name), .{ type = .BOOLEAN, boolean = false });
    }

    add_non_enumerable(vm, object, "Instant",        create_temporal_constructor(vm, "Instant"));
    add_non_enumerable(vm, object, "PlainDate",      create_temporal_constructor(vm, "PlainDate"));
    add_non_enumerable(vm, object, "PlainTime",      create_temporal_constructor(vm, "PlainTime"));
    add_non_enumerable(vm, object, "PlainDateTime",  create_temporal_constructor(vm, "PlainDateTime"));
    add_non_enumerable(vm, object, "ZonedDateTime",  create_temporal_constructor(vm, "ZonedDateTime"));
    add_non_enumerable(vm, object, "PlainYearMonth", create_temporal_constructor(vm, "PlainYearMonth"));
    add_non_enumerable(vm, object, "PlainMonthDay",  create_temporal_constructor(vm, "PlainMonthDay"));
    add_non_enumerable(vm, object, "Duration",       create_temporal_constructor(vm, "Duration"));
    add_non_enumerable(vm, object, "TimeZone",       create_temporal_constructor(vm, "TimeZone"));
    add_non_enumerable(vm, object, "Calendar",       create_temporal_constructor(vm, "Calendar"));

    now_object := allocate_object(vm);
    now_object.prototype = vm.object_prototype;
    add_non_enumerable(vm, object, "Now", .{ type = .OBJECT, object = now_object });
}
