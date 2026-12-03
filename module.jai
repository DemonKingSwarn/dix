Dix :: Any;  
Object :: Table(string, Any);
Array :: []Dix;

Expr_Kind :: enum {
  VARIABLE;
}

Expr :: union kind: Expr_Kind {
  .VARIABLE,, variable: struct { path: []string; };
}

Outcome :: enum {
  FOUND;
  UNKNOWN;
  STACK_OVERFLOW;
}

MAX_STACK_SIZE :: 100;

get_dix_value :: (root: Dix, path: ..string, level: int = 1) -> (value: Dix, outcome: Outcome) {
  if level > MAX_STACK_SIZE return Any.{}, .STACK_OVERFLOW;
  
  cursor := root; 
  for key: path {
    if cursor.type != cast(*Type_Info)Object return Any.{}, .UNKNOWN;
    object := cast(*Object)cursor.value_pointer;
    ok, next_cursor := table_find(object, key);
    if !ok return Any.{}, .UNKNOWN;
    cursor = next_cursor;
  }

  value, outcome := resolve_value(root, cursor, level);
  return value, outcome;
}

get_dix_value :: (root: Dix, $T: Type, path: ..string) -> *T {
  cursor, outcome := get_dix_value(root, ..path);
  if outcome != .FOUND return null;
  if cursor.type != cast(*Type_Info)T return null;
  return cursor.value_pointer;
}

get_dix_array_element :: (root: Dix, array: Array, index: int) -> (value: Dix, outcome: Outcome) {
  if index < 0 || index >= array.count return Any.{}, .UNKNOWN;
  value, outcome := resolve_value(root, array[index], 1);
  return value, outcome;
}

get_dix_array_element :: (root: Dix, $T: Type, array: Array, index: int) -> *T {
  value, outcome := get_dix_array_element(root, array, index);
  if outcome != .FOUND return null;
  if value.type != cast(*Type_Info)T return null;
  return value.value_pointer;
}

load_dix_from_file :: (file_path: string) -> (dix: Dix, ok: bool) {
  content, ok := read_entire_file(file_path); 
  if !ok return Any.{}, false;
  
  l: stb_lexer;

  string_store: [DIX_TOKEN_STORAGE]u8;

  stb_c_lexer_init(*l, content.data, content.data + content.count, string_store.data, string_store.count);

  value := New(Object);
  if !parse_object_body(file_path, *l, value) return Any.{}, false;
  return Any.{cast(*Type_Info)Object, value}, true;

}

// Write values and reference expressions as Dix source, replacing the destination on success.
write_dix_file :: (file_path: string, root: Dix) -> bool {
  if root.type != cast(*Type_Info)Object || !root.value_pointer return false;
  if !file_path return false;
  for file_path if it == 0 return false;

  text: String_Builder;
  defer reset(*text);
  if !write_object_fields(*text, root, 0, null) return false;
  return replace_dix_file(file_path, *text);
}

dump_value :: (root: Dix) {
  dump_value_impl :: (root: Dix, current: Dix, level: int, reference_depth: int) {
    if current.type == cast(*Type_Info)Array {
      array: *Array = current.value_pointer;
      print("[");
      for array.* {
        if it_index > 0 print(", ");
        dump_value_impl(root, it, level, reference_depth);
      }
      print("]");
      return;
    }

    if current.type.type == {
      case .FLOAT; #through;
      case .INTEGER; #through;
      case .STRING; print("\"%\"", current);
      case .BOOL; print("%", current);
      case .STRUCT;
        if current.type == cast(*Type_Info)Object {
          object : *Object = current.value_pointer; 
          print("{\n");
          for object {
            for 1..level+1 print("  "); print("% => ", it_index); 
            dump_value_impl(root, it, level + 1, reference_depth);
            print(",\n");
          }
          for 1..level print("  "); print("}");
        } else if current.type == cast(*Type_Info)Expr {
          if reference_depth >= MAX_STACK_SIZE {
            print("[STACK OVERFLOW]");
            return;
          }
          value, outcome := resolve_value(root, current, 0);
          if #complete outcome == {
            case .FOUND; dump_value_impl(root, value, level + 1, reference_depth + 1);
            case .UNKNOWN; print("[MISSING]");
            case .STACK_OVERFLOW; print("[STACK OVERFLOW]");
          }
        } else {
          assert(false, "unreachable");
        }
      case; assert(false, "unreachable");
    }
  }

  dump_value_impl(root, root, 0, 0);
}

#scope_file

DIX_TOKEN_STORAGE :: 1024;

Write_Parent :: struct {
  value: Dix;
  parent: *Write_Parent;
}

write_object_fields :: (text: *String_Builder, value: Dix, indent: int, parent: *Write_Parent) -> bool {
  frame := Write_Parent.{value, parent};
  object: *Object = value.value_pointer;
  for object {
    if !valid_dix_identifier(it_index) return false;
    for 0..indent-1 append(text, "  ");
    print_to_builder(text, "% = ", it_index);
    if !write_dix_value(text, it, indent, *frame) return false;
    append(text, ";\n");
  }
  return true;
}

write_dix_value :: (text: *String_Builder, value: Dix, indent: int, parent: *Write_Parent) -> bool {
  if !value.value_pointer return false;
  ancestor := parent;
  while ancestor {
    if ancestor.value.type == value.type && ancestor.value.value_pointer == value.value_pointer return false;
    ancestor = ancestor.parent;
  }

  if value.type == cast(*Type_Info)Object {
    object: *Object = value.value_pointer;
    if object.count == 0 {
      append(text, "{}");
      return true;
    }
    append(text, "{\n");
    if !write_object_fields(text, value, indent + 1, parent) return false;
    for 0..indent-1 append(text, "  ");
    append(text, "}");
  } else if value.type == cast(*Type_Info)Array {
    frame := Write_Parent.{value, parent};
    array: *Array = value.value_pointer;
    append(text, "[");
    for array.* {
      if it_index > 0 append(text, ",");
      append(text, "\n");
      for 0..indent append(text, "  ");
      if !write_dix_value(text, it, indent + 1, *frame) return false;
    }
    if array.count {
      append(text, "\n");
      for 0..indent-1 append(text, "  ");
    }
    append(text, "]");
  } else if value.type == cast(*Type_Info)Expr {
    expr: *Expr = value.value_pointer;
    if expr.kind != .VARIABLE return false;
    path := expr.variable.path;
    if !path.count || path[0] == "true" || path[0] == "false" return false;
    for path {
      if !valid_dix_identifier(it) return false;
      if it_index > 0 append(text, ".");
      append(text, it);
    }
  } else if value.type == cast(*Type_Info)string {
    literal := (cast(*string)value.value_pointer).*;
    if literal.count >= DIX_TOKEN_STORAGE return false;
    append(text, "\"");
    for literal {
      if it == {
        case 0; append(text, "\\0");
        case #char "\""; append(text, "\\\"");
        case #char "\\"; append(text, "\\\\");
        case #char "\n"; append(text, "\\n");
        case #char "\r"; append(text, "\\r");
        case #char "\t"; append(text, "\\t");
        case 12; append(text, "\\f");
        case; append(text, it);
      }
    }
    append(text, "\"");
  } else if value.type == cast(*Type_Info)float {
    number := (cast(*float)value.value_pointer).*;
    if !Math.is_finite(number) return false;
    // Nine significant digits round-trip a float32. Keep a float marker for whole numbers.
    literal := tprint("%", FormatFloat.{value = number, mode = .SHORTEST, trailing_width = 9, zero_removal = .NO});
    append(text, literal);
    for literal {
      if it == #char "." || it == #char "e" return true;
    }
    append(text, ".0");
  } else if value.type == cast(*Type_Info)int {
    print_to_builder(text, "%", (cast(*int)value.value_pointer).*);
  } else if value.type == cast(*Type_Info)bool {
    print_to_builder(text, "%", (cast(*bool)value.value_pointer).*);
  } else {
    return false;
  }
  return true;
}

valid_dix_identifier :: (name: string) -> bool {
  if !name.count || name.count >= DIX_TOKEN_STORAGE return false;
  for name {
    if is_alpha(it) || it == #char "_" || it == #char "$" || it >= 128 continue;
    if it_index == 0 || !is_digit(it) return false;
  }
  return true;
}

replace_dix_file :: (file_path: string, text: *String_Builder) -> bool {
  #if OS == .WINDOWS {
    Windows :: #import "Windows";
    Utf8 :: #import "Windows_Utf8";
    kernel32 :: #system_library "kernel32";
    GetTempFileNameW :: (directory: *u16, prefix: *u16, unique: u32, output: *u16) -> u32 #foreign kernel32;
    MoveFileExW :: (source: *u16, target: *u16, flags: u32) -> Windows.BOOL #foreign kernel32;
    MOVEFILE_REPLACE_EXISTING :: 1;

    directory := ".";
    for file_path {
      if it == #char "/" || it == #char "\\" directory = string.{it_index + 1, file_path.data};
    }
    if directory == "." && file_path.count >= 2 && file_path[1] == #char ":" directory = string.{2, file_path.data};
    directory_wide, directory_ok := Utf8.utf8_to_wide(directory,, allocator = temp);
    target, target_ok := Utf8.utf8_to_wide(file_path,, allocator = temp);
    if !directory_ok || !target_ok return false;
    prefix := Utf8.utf8_to_wide("dix",, allocator = temp);
    staging: [260]u16;
    if !GetTempFileNameW(directory_wide, prefix, 0, staging.data) return false;
    moved := false;
    defer if !moved Windows.DeleteFileW(staging.data);
    staging_path, path_ok := Utf8.wide_to_utf8(staging.data,, allocator = temp);
    if !path_ok || !write_entire_file(staging_path, text, do_reset = false) return false;
    moved = MoveFileExW(staging.data, target, MOVEFILE_REPLACE_EXISTING) != 0;
    return moved;
  } else {
    Posix :: #import "POSIX";
    staging := temp_c_string(tprint("%.XXXXXX", file_path));
    descriptor := Posix.mkstemp(staging);
    if descriptor < 0 return false;
    staging_path := to_string(staging);
    moved := false;
    defer if !moved file_delete(staging_path);
    stream := Posix.fdopen(descriptor, "wb");
    if !stream {
      Posix.close(descriptor);
      return false;
    }
    file: File;
    file.handle = stream;
    written := file_write(*file, text, do_reset = false);
    closed := Posix.fclose(stream) == 0;
    if !written || !closed return false;
    moved = file_move(staging_path, file_path);
    return moved;
  }
}

resolve_value :: (root: Dix, value: Dix, level: int) -> (Dix, Outcome) {
  if value.type != cast(*Type_Info)Expr return value, .FOUND;

  expr: *Expr = value.value_pointer;
  if #complete expr.kind == {
    case .VARIABLE;
      resolved, outcome := get_dix_value(root, ..expr.variable.path, level + 1);
      return resolved, outcome;
  }
  return value, .FOUND;
}

expect_tokens :: (file_path: string, l: *stb_lexer, expected_tokens: s64) -> (ok: bool) {
  stb_c_lexer_get_token(l);
  if l.token != expected_tokens {
    report_error(file_path, l, "ERROR: Unexpected token. Expected % but got %", expected_tokens, l.token);
    return false;
  }

  return true;
}

report_error :: (file_path: string, l: *stb_lexer, format_string: string, args: .. Any) {
  loc: stb_lex_location;
  stb_c_lexer_get_location(l, l.where_firstchar, *loc);
  print("%:%:%\n", file_path, loc.line_number, loc.line_offset);
  print(format_string, ..args);
  print("\n");
}

parse_value :: (file_path: string, l: *stb_lexer) -> value: Dix, ok: bool {
  stb_c_lexer_get_token(l);
  negative := l.token == #char "-";
  if negative {
    stb_c_lexer_get_token(l);
    if l.token != xx CLEX.intlit && l.token != xx CLEX.floatlit {
      report_error(file_path, l, "ERROR: Expected a number after '-'");
      return Any.{}, false;
    }
  }
  if l.token == {
    case #char "{";
      value := New(Object);
      if !parse_object_body(file_path, l, value) return Any.{}, false;
      // We expect parse_object_body to consume `}` for us
      return Any.{cast(*Type_Info)Object, value}, true;

    case #char "[";
      value, ok := parse_array(file_path, l);
      return value, ok;

    case xx CLEX.floatlit;
      value := New(float);
      value.* = xx l.real_number;
      if negative value.* = -value.*;
      return Any.{cast(*Type_Info)float, value}, true;

    case xx CLEX.intlit;
      digits := string.{l.where_lastchar - l.where_firstchar + 1, l.where_firstchar};
      number: int;
      // Decimal output must round-trip even where the lexer's C long is 32-bit.
      if digits.count == 1 || digits[0] != #char "0" {
        limit: u64 = 0x7fff_ffff_ffff_ffff;
        if negative limit += 1;
        magnitude: u64;
        for digits {
          digit := cast(u64)(it - #char "0");
          if !is_digit(it) || magnitude > (limit - digit) / 10 {
            report_error(file_path, l, "ERROR: Invalid or out-of-range integer");
            return Any.{}, false;
          }
          magnitude = magnitude * 10 + digit;
        }
        if negative && magnitude != 0 {
          number = -cast(int)(magnitude - 1) - 1;
        } else {
          number = cast(int)magnitude;
        }
      } else {
        number = xx l.int_number;
        if negative number = -number;
      }
      value := New(int);
      value.* = number;
      return Any.{cast(*Type_Info)int, value}, true;

    case xx CLEX.id;
      id := copy_string(to_string(l._string));
      if id == {
        case "true";
          value := New(bool);
          value.* = true;
          return Any.{cast(*Type_Info)bool, value}, true;
        case "false";
          value := New(bool);
          value.* = false;
          return Any.{cast(*Type_Info)bool, value}, true;
        case;
          path: [..]string;
          array_add(*path, id);
          // config.hero_data.name
          saved_l := l.*;
          stb_c_lexer_get_token(l);
          while l.token == #char "." {
            if !expect_tokens(file_path, l, xx CLEX.id) return Any.{}, false;
            array_add(*path, copy_string(to_string(l._string)));
            saved_l = l.*;
            stb_c_lexer_get_token(l);
          }
          l.* = saved_l;
         
          value := New(Expr);
          value.kind = .VARIABLE;
          value.variable.path = path; 
          
          return Any.{cast(*Type_Info)Expr, value}, true;
      }

    case xx CLEX.dqstring;
      value := New(string);
      value.* = copy_string(string.{l.string_len, l._string});
      return Any.{cast(*Type_Info)string, value}, true;

    case;
      report_error(file_path, l, "ERROR: Unexpected token %\n", l.token);
      return Any.{}, false;
   }

  assert(false, "unreachable");
  return Any.{}, false;
}

parse_array :: (file_path: string, l: *stb_lexer) -> (Dix, bool) {
  elements: [..]Dix;
  while true {
    saved_l := l.*;
    stb_c_lexer_get_token(l);
    if l.token == #char "]" break;
    l.* = saved_l;

    element, ok := parse_value(file_path, l);
    if !ok return Any.{}, false;
    array_add(*elements, element);

    stb_c_lexer_get_token(l);
    if l.token == #char "]" break;
    if l.token != #char "," {
      report_error(file_path, l, "ERROR: Expected ',' or ']' in array but got %", l.token);
      return Any.{}, false;
    }
  }

  value := New(Array);
  value.* = elements;
  return Any.{cast(*Type_Info)Array, value}, true;
}

parse_object_body :: (file_path: string, l: *stb_lexer, object: *Object) -> (ok: bool) {
  while true { 
    saved_l := l.*;
    stb_c_lexer_get_token(l);;
    if l.token == #char "}" || l.token == xx CLEX.eof return true;
    l.* = saved_l;

    if !expect_tokens(file_path, l, xx CLEX.id) return false;
    key := copy_string(to_string(l._string));
    if table_contains(object, key) {
      report_error(file_path, l, "ERROR: Redefinition of field %", key); 
      return false;
    }
    if !expect_tokens(file_path, l, #char "=") return false;
    value, ok := parse_value(file_path, l);
    if !ok return false;
    if !expect_tokens(file_path, l, #char ";") return false;
    table_add(object, key, value);
  }

  assert(false, "unreachable");
  return false;
}

#import,file "stb_c_lexer/module.jai";
#import "Basic";
#import "File";
#import "Hash_Table";
Math :: #import "Math";
