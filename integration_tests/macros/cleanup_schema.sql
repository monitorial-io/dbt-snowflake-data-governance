{% macro cleanup_schema(schema_name, database_name=none) %}
{#
    Drops a schema by name. Used by CI to clean up test schemas.
    Defaults to the target database; pass `database_name` to drop a schema in
    a different database (e.g. the governance database's POLICIES_OLD schema).

        dbt run-operation cleanup_schema --args '{schema_name: MY_SCHEMA}'
        dbt run-operation cleanup_schema --args '{schema_name: MY_SCHEMA, database_name: MY_DB}'
#}
{% set db = database_name if database_name else target.database %}
{% do run_query("DROP SCHEMA IF EXISTS " ~ db ~ "." ~ schema_name ~ " CASCADE") %}
{{ log("Dropped schema " ~ db ~ "." ~ schema_name, info=True) }}
{% endmacro %}
