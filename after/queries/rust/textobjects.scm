; extends

; Match whole list elements so commas inside a generic type or expression
; stay part of the parameter or argument.
([
  (parameters (_) @rust_parameter.inner)
  (closure_parameters (_) @rust_parameter.inner)
  (type_parameters (_) @rust_parameter.inner)
  (arguments (_) @rust_parameter.inner)
]
  (#not-lua-match? @rust_parameter.inner "^/[/*]")
  (#is-rust-parameter-item? @rust_parameter.inner))

[
  (type_item)
  (struct_item)
  (enum_item)
  (union_item)
  (trait_item)
  (impl_item)
] @type.outer

(compound_assignment_expr
  right: (_) @assignment.rhs) @assignment.outer
