main :: () {
    #if DEBUG_MEMORY defer report_memory_leaks();

    Test_Suite :: struct { name: string; proc: Test_Proc; }
    test_procs := Test_Suite.[
        .{ "test_array", test_array },
        .{ "test_arrow_functions", test_arrow_functions },
        .{ "test_async_await", test_async_await },
        .{ "test_automatic_semicolon_insertion", test_automatic_semicolon_insertion },
        .{ "test_boolean", test_boolean },
        .{ "test_classes", test_classes },
        .{ "test_closures", test_closures },
        .{ "test_console", test_console },
        .{ "test_date", test_date },
        .{ "test_destructuring", test_destructuring },
        .{ "test_error", test_error },
        .{ "test_exceptions", test_exceptions },
        .{ "test_fetch", test_fetch },
        .{ "test_file", test_file },
        .{ "test_gc", test_gc },
        .{ "test_generators", test_generators },
        .{ "test_global_this", test_global_this },
        .{ "test_http", test_http },
        .{ "test_json", test_json },
        .{ "test_loops", test_loops },
        .{ "test_map", test_map },
        .{ "test_math", test_math },
        .{ "test_modules", test_modules },
        .{ "test_number", test_number },
        .{ "test_object", test_object },
        .{ "test_object_extra", test_object_extra },
        .{ "test_operators", test_operators },
        .{ "test_parser", test_parser },
        .{ "test_print", test_print },
        .{ "test_promise", test_promise },
        .{ "test_realms", test_realms },
        .{ "test_recursion", test_recursion },
        .{ "test_router", test_router },
        .{ "test_set", test_set },
        .{ "test_spread", test_spread },
        .{ "test_string", test_string },
        .{ "test_switch", test_switch },
        .{ "test_regexp", test_regexp },
        .{ "test_symbol", test_symbol },
        .{ "test_template_literals", test_template_literals },
        .{ "test_timer", test_timer },
        .{ "test_typed_array", test_typed_array },
        .{ "test_vm_basic", test_vm_basic },
    ];

    has_error_global := false;
    for test_procs {
        has_error = false;

        start_time := seconds_since_init();
        it.proc();
        elapsed_ms := (seconds_since_init() - start_time) * 1000.0;

        if has_error {
            print("[ FAIL ] %", it.name);
            has_error_global = true;
        } else {
            print("[ PASS ] %", it.name);
        }

        padding := 30 - it.name.count;
        if padding < 0 then padding = 0;
        for 0..padding-1 print(" ");

        print("(% ms)\n", formatFloat(elapsed_ms, trailing_width=2, zero_removal=.NO));

        reset_temporary_storage();
    }

    if !has_error_global {
        print("\nAll tests passed! (%/%)\n", test_procs.count, test_procs.count);
    } else {
        print("\nSome tests failed!\n");
        exit(1);
    }
}

test :: (name: string, proc: Test_Proc) {
    context.test_name = name;
    proc();
}

test :: (proc: Test_Proc) {
    context.test_name = "unnamed";
    proc();
}

expect_global :: (name: string, $type: Value_Type, to_be: $T, location := #caller_location) {
    global := get_global(context.vm, name);
    value  := to_value(type, to_be);

    #if T == *void {
        if global.type != value.type {
            has_error = true;
            log_error("[%]: expect_global(%, .%, %) %", context.test_name, name, type, to_be, location);
        }

        return;
    }

    if !values_strict_equal(global, value) {
        has_error = true;
        log_error("[%]: expect_global(%, .%, %) - got type .%, number: % %", context.test_name, name, type, to_be, global.type, global.number, location);
    }
}

expect_property_exists :: (object: *Gc_Object, property_name: string, location := #caller_location) {
    found, _ := lookup_property(context.vm, object, property_name);
    if !found {
        has_error = true;
        log_error("[%]: expect_property_exists() - property '%' not found %", context.test_name, property_name, location);
    }
}

expect_object_property :: (vm: *Vm, value: Value, property_name: string, $type: Value_Type, to_be: $T, location := #caller_location) {
    if value.type != .OBJECT {
        has_error = true;
        log_error("[%]: expect_object_property() - not an object %", context.test_name, location);
        return;
    }

    found, property_value := lookup_property(vm, value.object, property_name);
    if !found {
        has_error = true;
        log_error("[%]: expect_object_property() - property '%' not found %", context.test_name, property_name, location);
        return;
    }

    expected := to_value(type, to_be);

    #if T == *void {
        if property_value.type != expected.type {
            has_error = true;
            log_error("[%]: expect_object_property(%, .%, %) - expected .%, got .% %", context.test_name, property_name, type, to_be, expected.type, property_value.type, location);
        }
        return;
    }

    if !values_strict_equal(property_value, expected) {
        has_error = true;
        log_error("[%]: expect_object_property(%, .%, %) - got incorrect value %", context.test_name, property_name, type, to_be, location);
    }
}

expect_not_null :: (pointer: *$T, location := #caller_location) {
    if pointer == null {
        has_error = true;
        log_error("[%]: expect_not_null() - pointer is null %", context.test_name, location);
    }
}

expect_equals :: (actual: $T, expected: T, location := #caller_location) {
    if actual != expected {
        has_error = true;
        log_error("[%]: expect_equals() - expected %, got % %", context.test_name, expected, actual, location);
    }
}

expect_true :: (actual: bool, location := #caller_location) {
    if !actual {
        has_error = true;
        log_error("[%]: expect_true() - expected true, got false %", context.test_name, location);
    }
}

expect_false :: (actual: bool, location := #caller_location) {
    if actual {
        has_error = true;
        log_error("[%]: expect_false() - expected false, got true %", context.test_name, location);
    }
}

expect_type :: (value: Value, expected: Value_Type, location := #caller_location) {
    if value.type != expected {
        has_error = true;
        log_error("[%]: expect_type() - expected .%, got .% %", context.test_name, expected, value.type, location);
    }
}

expect_value :: (value: Value, $type: Value_Type, to_be: $T, location := #caller_location) {
    expected := to_value(type, to_be);

    #if T == *void {
        if value.type != expected.type {
            has_error = true;
            log_error("[%]: expect_value(.%, %) - expected .%, got .% %", context.test_name, type, to_be, expected.type, value.type, location);
        }
        return;
    }

    if !values_strict_equal(value, expected) {
        has_error = true;
        log_error("[%]: expect_value(.%, %) - got incorrect value %", context.test_name, type, to_be, location);
    }
}

expect_global_property :: (name: string, $type: Value_Type, property_name: string, $property_type: Value_Type, to_be: $T, location := #caller_location) {
    global          := get_global(context.vm, name);
    found, property := lookup_property(context.vm, global.object, property_name);
    if !found {
        property = .{ type = .UNDEFINED };
    }

    if global.type != type {
        has_error = true;
        log_error("[%]: expect_global_property(%, .%, %, .%, %) %", context.test_name, name, type, property_name, property_type, to_be, location);
        return;
    }

    value := to_value(property_type, to_be);

    if !values_strict_equal(property, value) {
        has_error = true;
        log_error("[%]: expect_global_property(%, .%, %, .%, %) %", context.test_name, name, type, property_name, property_type, to_be, location);
    }
}

expect_global_approx :: (name: string, to_be: float64, epsilon: float64 = 0.00001, location := #caller_location) {
    global := get_global(context.vm, name);
    if global.type != .NUMBER {
        has_error = true;
        log_error("[%]: expect_global_approx(%, %) - expected number, got .% %", context.test_name, name, to_be, global.type, location);
        return;
    }

    if abs(global.number - to_be) >= epsilon {
        has_error = true;
        log_error("[%]: expect_global_approx(%, %) - got % %", context.test_name, name, to_be, global.number, location);
    }
}

expect_total_objects :: (expected: int, location := #caller_location) {
    actual := context.vm.gc.young_object_count + context.vm.gc.old_object_count;
    if actual != expected {
        has_error = true;
        log_error("[%]: expect_total_objects() - expected %, got % %", context.test_name, expected, actual, location);
    }
}

expect_array_count :: (name: string, expected_count: int, location := #caller_location) {
    value := get_global(context.vm, name);
    expect_array_count(value, expected_count, location = location);
}

expect_object_fields_count :: (name: string, expected_count: int, location := #caller_location) {
    value := get_global(context.vm, name);
    expect_object_fields_count(value, expected_count, location = location);
}

expect_array_element :: (name: string, index: int, $type: Value_Type, to_be: $T, location := #caller_location) -> Value {
    value := get_global(context.vm, name);
    return expect_array_element(value, index, type, to_be, location = location);
}

expect_array_count :: (array_value: Value, expected_count: int, location := #caller_location) {
    if array_value.type != .ARRAY {
        has_error = true;
        log_error("[%]: expect_array_count(%) - not an array %", context.test_name, expected_count, location);
        return;
    }
    if array_value.object.elements.count != expected_count {
        has_error = true;
        log_error("[%]: expect_array_count(%) - expected %, got % %", context.test_name, expected_count, expected_count, array_value.object.elements.count, location);
    }
}

expect_object_fields_count :: (object_value: Value, expected_count: int, location := #caller_location) {
    if object_value.type != .OBJECT {
        has_error = true;
        log_error("[%]: expect_object_fields_count(%) - not an object %", context.test_name, expected_count, location);
        return;
    }
    if object_value.object.fields.count != expected_count {
        has_error = true;
        log_error("[%]: expect_object_fields_count(%) - expected %, got % %", context.test_name, expected_count, expected_count, object_value.object.fields.count, location);
    }
}

expect_array_element :: (array_value: Value, index: int, $type: Value_Type, to_be: $T, location := #caller_location) -> Value {
    if array_value.type != .ARRAY {
        has_error = true;
        log_error("[%]: expect_array_element(%, .%, %) - not an array %", context.test_name, index, type, to_be, location);
        return .{};
    }
    if index < 0 || index >= array_value.object.elements.count {
        has_error = true;
        log_error("[%]: expect_array_element(%, .%, %) - out of bounds (count: %) %", context.test_name, index, type, to_be, array_value.object.elements.count, location);
        return .{};
    }

    element := array_value.object.elements[index];
    expected_value := to_value(type, to_be);

    #if T == *void {
        if element.type != expected_value.type {
            has_error = true;
            log_error("[%]: expect_array_element(%, .%, %) %", context.test_name, index, type, to_be, location);
        }
        return element;
    }

    if !values_strict_equal(element, expected_value) {
        has_error = true;
        log_error("[%]: expect_array_element(%, .%, %) %", context.test_name, index, type, to_be, location);
    }

    return element;
}

to_value :: ($type: Value_Type, value: $T) -> Value
#modify {
    if T == {
        case bool;    return type == .BOOLEAN;
        case int;     return type == .NUMBER;
        case float32; return type == .NUMBER;
        case float64; return type == .NUMBER;
        case string;  return type == .STRING;
        case *Gc_Object; return type == .OBJECT || type == .ARRAY || type == .FUNCTION || type == .GENERATOR;
        case *void;   return true;
    }

    return false;
} {
    js_value := Value.{ type = type };

    #if T == {
        case bool;    js_value.boolean = xx value;
        case int;     js_value.number  = xx value;
        case float32; js_value.number  = xx value;
        case float64; js_value.number  = xx value;
        case string;  js_value.s       = value;
        case *Gc_Object; js_value.object = value;
    }

    return js_value;
};

run_test :: (code: string, permissions: Permission = 0, caller_scope := #scope_caller) #expand {
    vm_to_free := run(code, permissions = permissions, silence_console_output = true);
    context.vm = vm_to_free;

    defer,scope(caller_scope) {
        deinit(vm_to_free.program);
        deinit(vm_to_free);
    }
}

Test_Proc :: #type () -> ();

has_error := false;

#add_context test_name: string;
#add_context vm: *Vm;

#load "arrow_functions.jai";
#load "async_await.jai";
#load "automatic_semicolon_insertion.jai";
#load "classes.jai";
#load "closures.jai";
#load "destructuring.jai";
#load "exceptions.jai";
#load "gc.jai";
#load "generators.jai";
#load "loops.jai";
#load "modules.jai";
#load "object_extra.jai";
#load "operators.jai";
#load "parser.jai";
#load "realms.jai";
#load "recursion.jai";
#load "router.jai";
#load "spread.jai";
#load "switch.jai";
#load "template_literals.jai";
#load "vm_basic.jai";

#load "extensions/array.jai";
#load "extensions/boolean.jai";
#load "extensions/date.jai";
#load "extensions/error.jai";
#load "extensions/fetch.jai";
#load "extensions/file.jai";
#load "extensions/global_this.jai";
#load "extensions/http.jai";
#load "extensions/json.jai";
#load "extensions/map.jai";
#load "extensions/math.jai";
#load "extensions/number.jai";
#load "extensions/object.jai";
#load "extensions/print.jai";
#load "extensions/promise.jai";
#load "extensions/set.jai";
#load "extensions/string.jai";
#load "extensions/typed_array.jai";
#load "extensions/symbol.jai";
#load "extensions/console.jai";
#load "extensions/timer.jai";
#load "extensions/regexp.jai";

#import "Basic" () (MEMORY_DEBUGGER = DEBUG_MEMORY, TEMP_ALLOCATOR_OVERWRITE_MEMORY = false);
#import "File";
#import "Math";
#import "String";

#import,file "../module.jai";
#import,dir "../../Http_Server";

#if OS == .LINUX {
    #import "Curl" () (LINUX_USE_SYSTEM_LIBRARY = true);
}