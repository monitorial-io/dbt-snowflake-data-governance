{% macro apply_row_access_policy() %}
    {% if execute %}
        {% set materialization_map = {"table": "table", "view": "view", "incremental": "table", "snapshot": "table", "immutable_table" : "table", "materialized_view" : "view"} %}
        {%- set model_database = model.database|upper -%}
        {%- set model_schema =  model.schema|upper -%}
        {%- set model_schema_full = model_database + '.' + model_schema -%}
        {%- set model_alias = model.alias|upper -%}
        {%- set materialization = materialization_map[model.config.get("materialized")] -%}
        {% set _row_access_policy_data = dbt_monitorial_datagovernance.get_model_meta_item("access_policy", model) %}
        {% if _row_access_policy_data is none %}
            {% set _row_access_policy_data = dbt_monitorial_datagovernance.get_model_meta_item("row_access_policy", model) %}
        {% endif %}
        {%- set dbt_row_access_policies = _row_access_policy_data if _row_access_policy_data else [] -%}
        {% if materialization in ["table", "view"] %}
            {%- call statement('main', fetch_result=True) -%}
                select
                    POLICY_NAME, REF_ARG_COLUMN_NAMES, UPPER(POLICY_DB) as POLICY_DB, UPPER(POLICY_SCHEMA) as POLICY_SCHEMA
                from table(information_schema.policy_references(ref_entity_name => '{{model_schema_full}}.{{model_alias}}', ref_entity_domain=> 'table'))
                where policy_kind = 'ROW_ACCESS_POLICY';
            {%- endcall -%}
            {%- set existing_row_access_policies_for_table_all = load_result('main')['data'] -%}
            {%- set current_policy_database = var("data_governance_database")|upper -%}
            {%- set current_policy_schema = var("policy_store")|upper -%}
            {%- set existing_row_access_policies_for_table = existing_row_access_policies_for_table_all | selectattr('2','equalto',current_policy_database) | selectattr('3','equalto',current_policy_schema) | list -%}

            {# Remove this same-named row access policy from any governance location explicitly declared via the
               `previous_policy_locations` var, BEFORE adding/replacing the policy at the current location below.
               Snowflake allows only one row access policy per table/view, so a leftover policy from a previous
               location must be dropped first or the add below would fail. Only explicitly declared locations are
               cleaned up -- policies in other databases/schemas that were never declared as superseded are left
               untouched. #}
            {%- set previous_policy_locations = var("previous_policy_locations", []) -%}
            {% if previous_policy_locations|length > 0 and dbt_row_access_policies|length > 0 %}
                {% for stale_policy in existing_row_access_policies_for_table_all %}
                    {% set stale_policy_name = stale_policy[0] %}
                    {% set stale_policy_db = stale_policy[2] %}
                    {% set stale_policy_schema = stale_policy[3] %}
                    {% set previous_location_flag = namespace(is_declared=false) %}
                    {% for previous_location in previous_policy_locations %}
                        {% if stale_policy_db == previous_location.database|upper and stale_policy_schema == previous_location.schema|upper %}
                            {% set previous_location_flag.is_declared = true %}
                        {% endif %}
                    {% endfor %}
                    {% if previous_location_flag.is_declared and (stale_policy_db != current_policy_database or stale_policy_schema != current_policy_schema) %}
                        {% for dbt_policy in dbt_row_access_policies %}
                            {% if dbt_policy.get("name")|lower == stale_policy_name|lower %}
                                {{ log("Removing stale row access policy " ~ stale_policy_name ~ " from declared previous location " ~ stale_policy_db ~ "." ~ stale_policy_schema ~ " on model " ~ model_schema|lower ~ "." ~ model_alias|lower, info=True) }}
                                {%- call statement('unset_stale_policy_statement', fetch_result=True) -%}
                                    alter {{materialization}} {{model_schema|upper}}.{{model_alias}} drop row access policy "{{stale_policy_db}}"."{{stale_policy_schema}}"."{{stale_policy_name|upper}}";
                                {%- endcall -%}
                                {% set stale_result = load_result('unset_stale_policy_statement')%}
                                {% if not dbt_monitorial_datagovernance.is_statement_success(stale_result['response']) %}
                                    {{ log("ERROR removing stale row access policy " ~ stale_policy_name ~ " from declared previous location " ~ stale_policy_db ~ "." ~ stale_policy_schema ~ " on model '" ~ model_alias|lower ~ "' ............... [" ~ stale_result["response"]|string ~ "]", info=True) }}
                                    {{ log(stale_result.data, info=True) }}
                                {% else %}
                                    {{ log(model_alias|lower ~ ' ==> removed stale row access policy ' ~ stale_policy_name ~ ' from declared previous governance location ' ~ stale_policy_db ~ '.' ~ stale_policy_schema ~ ' ............... [SUCCESS]', info=True) }}
                                {% endif %}
                            {% endif %}
                        {% endfor %}
                    {% endif %}
                {% endfor %}
            {% endif %}

            {% if _row_access_policy_data is not none %}
                {% if dbt_row_access_policies|length == 0 and existing_row_access_policies_for_table|length > 0 %}
                    {% set policy_name = existing_row_access_policies_for_table[0][0] %}
                    {{ dbt_monitorial_datagovernance.drop_row_access_policy(materialization, model_schema, model_alias, policy_name)}}
                {% elif existing_row_access_policies_for_table|length == 0 %}
                    {% for dbt_policy in dbt_row_access_policies %}
                        {% set policy_name = dbt_policy.get("name") %}
                        {% set columns = dbt_policy.get("columns") %}
                        {{ dbt_monitorial_datagovernance.add_row_access_policy(materialization, model_schema, model_alias, policy_name, columns)}}
                    {% endfor %}
                {% else %} 
                    {% set policies_to_drop = [] %}
                    {% set policies_no_change = [] %}
                    {% for policy in existing_row_access_policies_for_table %}
                        {% set existing_policy_name = policy[0] | lower%}
                        {% set existing_columns_raw = policy[1] %}
                        {% if existing_columns_raw is string %}
                            {% if existing_columns_raw.startswith('[') and existing_columns_raw.endswith(']') %}
                                {# Parse the string representation of a list #}
                                {% set existing_columns_str = existing_columns_raw[1:-1] %}
                                {% set existing_columns = [] %}
                                {% for item in existing_columns_str.split(',') %}
                                    {% set clean_item = item.strip().strip('"').strip("'") %}
                                    {% if clean_item %}
                                        {% do existing_columns.append(clean_item | lower) %}
                                    {% endif %}
                                {% endfor %}
                            {% else %}
                                {% set existing_columns = [existing_columns_raw | lower] %}
                            {% endif %}
                        {% elif existing_columns_raw is iterable %}
                            {% set existing_columns = existing_columns_raw %}
                        {% else %}
                            {% set existing_columns = [existing_columns_raw | lower] %}
                        {% endif %}
                        {% for dbt_policy in dbt_row_access_policies %}
                            {% set policy_name = dbt_policy.get("name") | lower%}
                            {% set columns = dbt_policy.get("columns") %}
                            {% if existing_policy_name | lower == policy_name | lower and existing_columns|sort != columns|sort %}
                                {% do policies_to_drop.append(existing_policy_name) %}

                                {% break %}
                            {% elif existing_policy_name  == policy_name and existing_columns|sort == columns|sort %}
                                {% do policies_no_change.append(policy_name) %}
                                {% set policy_found = true %}
                                {% break %}
                            {% endif %}
                        {% endfor %}
                        {% if existing_policy_name not in policies_no_change %}
                            {% do policies_to_drop.append(existing_policy_name) %}
                        {% endif %}
                    {% endfor %}
                    {% for existing_policy_name in policies_to_drop %}
                        {% do log("Dropping policy: " ~ existing_policy_name, info=True) %}
                        {{ dbt_monitorial_datagovernance.drop_row_access_policy(materialization, model_schema, model_alias, existing_policy_name)}}
                    {% endfor %}
                    {% for dbt_policy in dbt_row_access_policies %}
                        {% set policy_name = dbt_policy.get("name") %}
                        {% set columns = dbt_policy.get("columns") %}
                        {% if policy_name not in policies_no_change %}
                            {{ dbt_monitorial_datagovernance.add_row_access_policy(materialization, model_schema, model_alias, policy_name, columns)}}
                        {% else %}
                            {% do log("Policy " ~ policy_name ~ " already exists with the same columns, skipping addition.", info=True) %}
                        {% endif %}
                    {% endfor %}
                {% endif %}
            {% elif existing_row_access_policies_for_table|length > 0 %}
                {% set policy_name = existing_row_access_policies_for_table[0][0] %}
                {{ dbt_monitorial_datagovernance.drop_row_access_policy(materialization, model_schema, model_alias, policy_name)}}
            {% endif %}
        {% endif %}
    {% endif %}
{% endmacro %}