; extends

(type_alias_statement) @type.outer

([
  (module (_) @navigation_statement.outer)
  (block (_) @navigation_statement.outer)
]
  (#is-code? @navigation_statement.outer))

(named_expression value: (_) @assignment.rhs) @assignment.outer
