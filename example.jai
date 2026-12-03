#import "Basic";
#import,file "./module.jai";

main :: () {
  input_path := "./config.dix";  
  dix, ok := load_dix_from_file(input_path);
  if !ok exit(1);

  name := get_dix_value(dix, string, "config", "hero_data", "name").*;
  health := get_dix_value(dix, int, "config", "hero_data", "max_health").*;
  another_var := get_dix_value(dix, int, "config", "another_var").*;
  max_oxygen := get_dix_value(dix, float, "config", "hero_data", "max_oxygen").*;
  is_diving := get_dix_value(dix, bool, "config", "hero_data", "is_diving").*;

  print("name: %\nhealth: %\noxygen: %\nis_diving: %\nanother_var: %\n", name, health, max_oxygen, is_diving, another_var);

  items := get_dix_value(dix, Array, "items");
  empty := get_dix_value(dix, Array, "empty");
  if items == null || empty == null then exit(1);

  first := get_dix_array_element(dix, int, items.*, 0);
  if first == null exit(1);

  print("items count: %\nfirst item: %\nempty count: %\n", items.count, first.*, empty.count);

  // The first item references default_health, so this updates the referenced field.
  first.* += 5;
  output_path := "./config.generated.dix";
  if !write_dix_file(output_path, dix) {
    print("Could not write %\n", output_path);
    exit(1);
  }

  saved, loaded := load_dix_from_file(output_path);
  if !loaded exit(1);
  saved_items := get_dix_value(saved, Array, "items");
  saved_empty := get_dix_value(saved, Array, "empty");
  oxygen_drain := get_dix_value(saved, float, "oxygen_drain");
  if saved_items == null || saved_empty == null || oxygen_drain == null then exit(1);
  saved_first := get_dix_array_element(saved, int, saved_items.*, 0);
  torch := get_dix_array_element(saved, string, saved_items.*, 1);
  rope := get_dix_array_element(saved, Object, saved_items.*, 2);
  flags := get_dix_array_element(saved, Array, saved_items.*, 3);
  if saved_first == null || torch == null || rope == null || flags == null then exit(1);
  first_flag := get_dix_array_element(saved, bool, flags.*, 0);
  if first_flag == null exit(1);

  print("Reloaded %\nfirst item: %\ntorch: %\nrope fields: %\nfirst flag: %\nempty count: %\noxygen drain: %\n",
    output_path, saved_first.*, torch.*, rope.count, first_flag.*, saved_empty.count, oxygen_drain.*);
}


