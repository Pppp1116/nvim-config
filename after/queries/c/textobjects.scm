; extends

(type_definition) @type.outer
(union_specifier body: (_)) @type.outer

; Standalone forward declarations, excluding type references in declarators.
([
  (struct_specifier !body)
  (union_specifier !body)
  (enum_specifier !body)
] @type.outer
  (#has-parent? @type.outer translation_unit compound_statement declaration_list))

((assignment_expression right: (_) @assignment.rhs) @assignment.outer
  (#not-has-parent? @assignment.outer expression_statement))
