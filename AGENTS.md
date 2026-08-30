# Pulsar - Code Rules & Guidelines

All Jai files in the project must strictly follow these rules for structure and naming.

---

## 1. File Section Order (Strict Top-to-Bottom)

Every `.jai` file must be organized in the following order from top to bottom. Any section that has no content should be omitted:

1. **Public functions**
2. **Public types** (`struct`, `enum`, `enum_flags`, `#type`)
3. **Public constants**
4. **Public variables**
5. `#scope_module` *(if the file is part of a module)*
6. **Module functions**
7. **Module types**
8. **Module constants**
9. **Module variables**
10. `#scope_file`
11. **File functions**
12. **File types**
13. **File constants**
14. **File variables**
15. **Imports and module parameters** (`#import`, `#load`, `#module_parameters`, etc. placed at the bottom or under their respective scope)

---

## 2. Zero Abbreviations in Symbol Names

In this project, there must be **zero abbreviated symbols of any kind**. All identifiers must be written out fully and descriptively:

- **Loop and Index Variables**:
  - Use `index`, `token_index`, `instruction_index`, `cache_index`, `argument_index` (never `i`, `j`, `k`, `idx`).
- **Pointers and Iteration**:
  - Use `cursor`, `pointer`, `start_pointer`, `end_pointer`, `current_pointer` (never `t`, `p`, `ptr`, `curr`, `pos`).
- **Characters and Strings**:
  - Use `character`, `string_value`, `name_string`, `buffer` (never `c`, `str`, `buf`, `cp`).
- **Values, Arguments, and Parameters**:
  - Use `value`, `argument`, `arguments`, `parameter`, `parameters` (never `val`, `v1`, `v2`, `arg`, `param`).
- **Environments and Contexts**:
  - Use `environment`, `parent_environment`, `base_environment`, `previous_environment`, `try_context` (never `env`, `ctx`, `prev_env`).
- **Results, Return Values, and Lengths**:
  - Use `result`, `return_value`, `length`, `array_length_value` (never `res`, `ret_val`, `len`).
- **Functions and Objects**:
  - Use `function`, `target_object`, `prototype`, `generator_function` (never `fn`, `func`, `obj`, `proto`).
- **Booleans and States**:
  - Use `is_array`, `is_function`, `found_getter`, `found_setter`, `is_line_terminator_character` (never `is_arr`, `is_func`, `found_g`, `is_lt`).

### Exceptions

- Jai reserved keywords where a full name would collide with the language (e.g., `op` in AST structures because `operator` is a reserved keyword in Jai).

---

## 3. Test Structure & Guidelines

All test files under `modules/JavaScript/tests/` must follow these conventions:

- **Suite Function Name**:
  - Each test file defines an entry point named `test_<feature_name> :: ()` (e.g. `test_arrow_functions :: ()`).
  - The suite must be loaded via `#load` and registered in `test_procs` within `modules/JavaScript/tests/main.jai`.

- **Test Blocks**:
  - Group individual test cases using `test("description", () => { ... })` or `test(() => { ... })`. Providing a descriptive test name is encouraged for clearer failure logs.

- **Embedded JavaScript Code**:
  - Define JavaScript snippets using `#string JS ... JS;`.

- **Execution & Async Handling**:
  - Call `run_test(code);` to execute the script in a fresh VM environment.
  - For asynchronous code, promises, or async functions, invoke `run_microtasks(context.vm);` before asserting results.

- **Assertions**:
  - Use the built-in expectation helpers:
    - `expect_global("name", .TYPE, expected_value)`
    - `expect_object_property(vm, object_value, "property_name", .TYPE, expected_value)`
    - `expect_property_exists(object, "property_name")`
    - `expect_exception(message)`
    - `expect_not_null(pointer)`
