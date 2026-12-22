print :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool = false) -> Value {
    for arguments {
        if #complete it.type == {
            case .UNDEFINED;       print("undefined");
            case .NULL;            print("null");
            case .NUMBER;          print("%", it.number);
            case .OBJECT;          print("[object Object]");
            case .ARRAY;           print("[object Array]");
            case .BOOLEAN;         print("%", it.boolean);
            case .FUNCTION;        print("[object Function]");
            case .NATIVE_FUNCTION; print("[object NativeFunction]");
            case .STRING;          print("%", it.s);
            case .GENERATOR;       print("[object Generator]");
            case .SYMBOL;
                if it.symbol_object.primitive_value.type == .STRING print("Symbol(%)", it.symbol_object.primitive_value.s);
                else print("Symbol()");
            case .BIGINT;          print("%n", format_big_int_to_string(it.big_integer, 10));
            case .EMPTY;           print("<empty>");
        }

        if it_index < arguments.count - 1 print(" ");
    }

    print("\n");

    return .{};
}

#scope_module

init_vm_print :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "print", print, length = 1.0, has_prototype = false);
    if !object return;
}
