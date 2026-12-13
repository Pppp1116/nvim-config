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

([
  (translation_unit [(declaration) (type_definition)] @navigation_statement.outer)
  (compound_statement (_) @navigation_statement.outer)
  (field_declaration_list (_) @navigation_statement.outer)
  (preproc_if (_) @navigation_statement.outer)
  (preproc_elif (_) @navigation_statement.outer)
  (preproc_else (_) @navigation_statement.outer)
]
  (#is-code? @navigation_statement.outer))

((assignment_expression right: (_) @assignment.rhs) @assignment.outer
  (#not-has-parent? @assignment.outer expression_statement))
