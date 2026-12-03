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

  //dump_value(dix);

  print("name: %\nhealth: %\noxygen: %\nis_diving: %\nanother_var: %\n", name, health, max_oxygen, is_diving, another_var);

  items := get_dix_value(dix, Array, "items");
  empty := get_dix_value(dix, Array, "empty");
  if items == null || empty == null then exit(1);

  first, outcome := get_dix_array_element(dix, items.*, 0);
  if outcome != .FOUND exit(1);

  print("items count: %\nfirst item: %\nempty count: %\n", items.count, first, empty.count);
}


