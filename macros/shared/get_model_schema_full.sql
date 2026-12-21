{% macro get_model_schema_full(model) %}
    {#- `model.database` is null when `generate_database_name` returns `none` (e.g. the
        `farmlands_data_platform` root-project case, which omits the database so compiled
        refs resolve relative to whichever database they're cloned into). Building
        `model_database + '.' + model_schema` against a null database produces a leading
        '.' (e.g. '.SCHEMA_NAME'), which breaks `policy_references`/`tag_references_all_columns`
        lookups. Fall back to `target.database`, since that's where the model actually
        resolves when no database is specified. #}
    {%- set model_database = model.database if model.database else target.database -%}
    {%- if not model_database -%}
        {%- do exceptions.raise_compiler_error("get_model_schema_full: unable to resolve a database for model '" ~ model.schema ~ "." ~ model.alias ~ "' -- both model.database and target.database are unset") -%}
    {%- endif -%}
    {{ return(model_database|upper ~ '.' ~ model.schema|upper) }}
{% endmacro %}
