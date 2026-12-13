; extends

((assignment_statement) @lua_assignment.outer
  (#not-has-parent? @lua_assignment.outer variable_declaration))

(variable_declaration (assignment_statement)) @lua_assignment.outer
