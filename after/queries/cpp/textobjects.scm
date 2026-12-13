; extends

(alias_declaration) @type.outer
(template_declaration (alias_declaration)) @type.outer

((class_specifier !body) @type.outer
  (#has-parent? @type.outer translation_unit compound_statement declaration_list))
