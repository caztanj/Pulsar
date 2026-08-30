#module_parameters () (TRACE_ALLOCATIONS := false, TRACE_GARBAGE_COLLECTION := false);

run :: (code: string, optimize := true, permissions: Permission = 0, silence_console_output := false) -> *Vm {
    tokens: [] Token;
    ast_program: *Ast_Program;
    has_error: bool;
    error_message: string;

    original_allocator := context.allocator;
    {
        push_allocator(temp);
        has_error, error_message, tokens = tokenize(code);
        if has_error {
            push_allocator(original_allocator);
            vm := New(Vm);
            throw_exception(vm, Value.{ type = .STRING, s = allocate_string(vm, error_message) });
            return vm;
        }
        ast_program = build_ast(code, tokens);
        if ast_program.has_error {
            push_allocator(original_allocator);
            vm := New(Vm);
            throw_exception(vm, Value.{ type = .STRING, s = allocate_string(vm, ast_program.error_message) });
            return vm;
        }

        if optimize optimize_ast(ast_program);
    }

    bytecode := generate_bytecode(ast_program);
    if bytecode.has_error {
        vm := New(Vm);
        vm.program = bytecode;
        throw_exception(vm, Value.{ type = .STRING, s = allocate_string(vm, bytecode.error_message) });
        return vm;
    }

    if optimize optimize_bytecode(bytecode);

    vm := run_bytecode(bytecode, permissions = permissions, execute_main_function = false);
    vm.silence_console_output = silence_console_output;
    execute_main(vm, bytecode);
    collect_garbage_major(vm);

    return vm;
}

get_global :: (vm: *Vm, name: string) -> Value {
    found, index := get_global_index(vm, name);
    if !found return .{ type = .UNDEFINED };

    return vm.current_realm.globals[index];
}

set_global :: (vm: *Vm, name: string, value: Value) {
    found, index := get_global_index(vm, name);
    if !found return;

    vm.current_realm.globals[index] = value;
}

create_realm :: (vm: *Vm) -> *Realm {
    realm := New(Realm);
    realm.globals = NewArray(vm.program.globals.count, Value);
    array_add(*vm.realms, realm);

    old_realm := vm.current_realm;
    vm.current_realm = realm;
    init_common_vm_globals(vm);
    vm.current_realm = old_realm;

    return realm;
}

switch_realm :: (vm: *Vm, realm: *Realm) -> *Realm {
    old_realm := vm.current_realm;
    vm.current_realm = realm;
    return old_realm;
}

Permission :: enum_flags {
    NETWORK;
    FILESYSTEM;
}

#load "ast.jai";
#load "ast_rewriter.jai";
#load "bytecode_generator.jai";
#load "bytecode_rewriter.jai";
#load "bytecode_runner.jai";
#load "gc.jai";
#load "object.jai";
#load "tokenizer.jai";

#load "extensions/array.jai";
#load "extensions/boolean.jai";
#load "extensions/date.jai";
#load "extensions/fetch.jai";
#load "extensions/file.jai";
#load "extensions/global_this.jai";
#load "extensions/http.jai";
#load "extensions/json.jai";
#load "extensions/map.jai";
#load "extensions/math.jai";
#load "extensions/intl.jai";
#load "extensions/number.jai";
#load "extensions/object.jai";
#load "extensions/print.jai";
#load "extensions/console.jai";
#load "extensions/promise.jai";
#load "extensions/router.jai";
#load "extensions/set.jai";
#load "extensions/string.jai";
#load "extensions/typed_array.jai";
#load "extensions/array_buffer.jai";
#load "extensions/data_view.jai";
#load "extensions/timer.jai";
#load "extensions/error.jai";
#load "extensions/regexp.jai";
#load "extensions/symbol.jai";
#load "extensions/function.jai";
#load "extensions/reflect.jai";
#load "extensions/proxy.jai";
#load "extensions/disposable_stack.jai";
#load "extensions/atomics.jai";
#load "extensions/bigint.jai";
#load "extensions/uri.jai";
#load "extensions/finalization_registry.jai";
#load "extensions/weak_ref.jai";
#load "extensions/weak_map.jai";
#load "extensions/weak_set.jai";
#load "extensions/temporal.jai";
#load "extensions/iterator.jai";

#scope_module

#import "Basic";
#import "File";
#import "File_Utilities";
#import "Hash_Table";
#import "Math";
#import "Random";
#import "Socket";
#import "String";
#import "Thread";

#import,dir "../Http_Server";
#import,dir "../Http_Client";

Uniform :: #import,dir "../Uniform";
