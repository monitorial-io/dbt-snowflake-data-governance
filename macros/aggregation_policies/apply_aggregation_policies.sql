{% macro apply_aggregation_policies() %}
    {% if execute %}
        {% set materialization_map = {"table": "table", "view": "view", "incremental": "table", "snapshot": "table", "immutable_table" : "table", "materialized_view" : "view"} %}

        {%- set model_database = model.database|upper -%}
        {%- set model_schema =  model.schema|upper -%}
        {%- set model_schema_full = model_database + '.' + model_schema -%}
        {%- set model_alias = model.alias|upper -%}
        {%- set materialization = materialization_map[model.config.get("materialized")] -%}
        {% set _aggregation_policy_data = dbt_monitorial_datagovernance.get_model_meta_item("aggregation_policies", model) %}
        {%- set dbt_aggregation_policies = _aggregation_policy_data if _aggregation_policy_data else [] -%}
        {% if materialization in ["table", "view"] %}
            {%- call statement('main', fetch_result=True) -%}
                select POLICY_NAME, REF_ARG_COLUMN_NAMES, UPPER(POLICY_DB) as POLICY_DB, UPPER(POLICY_SCHEMA) as POLICY_SCHEMA
                from table(information_schema.policy_references(ref_entity_name => '{{model_schema_full}}.{{model_alias}}', ref_entity_domain=> 'table'))
                where policy_kind = 'AGGREGATION_POLICY';
            {%- endcall -%}
            {%- set existing_aggrgegate_policies_for_table_all = load_result('main')['data'] -%}
            {%- set current_policy_database = var("data_governance_database")|upper -%}
            {%- set current_policy_schema = var("policy_store")|upper -%}
            {%- set existing_aggrgegate_policies_for_table = existing_aggrgegate_policies_for_table_all | selectattr('2','equalto',current_policy_database) | selectattr('3','equalto',current_policy_schema) | list -%}

            {# Remove any aggregation policy attached at a governance location explicitly declared via the
               `previous_policy_locations` var, BEFORE adding/replacing the policy at the current location below.
               Snowflake allows only one aggregation policy per table/view, so a leftover policy from a previous
               location must be dropped first or the add below would fail. Cleanup runs regardless of what (if
               anything) is currently desired, and regardless of the stale policy's name, so a renamed or removed
               policy doesn't get stranded at the old location and block future adds. Only explicitly declared
               locations are cleaned up -- policies in other databases/schemas that were never declared as
               superseded are left untouched. #}
            {%- set previous_policy_locations = var("previous_policy_locations", []) -%}
            {% if previous_policy_locations|length > 0 %}
                {% for stale_policy in existing_aggrgegate_policies_for_table_all %}
                    {% set stale_policy_name = stale_policy[0] %}
                    {% set stale_columns_raw = stale_policy[1] %}
                    {% set stale_policy_db = stale_policy[2] %}
                    {% set stale_policy_schema = stale_policy[3] %}
                    {% set previous_location_flag = namespace(is_declared=false) %}
                    {% for previous_location in previous_policy_locations %}
                        {% if stale_policy_db == previous_location.database|upper and stale_policy_schema == previous_location.schema|upper %}
                            {% set previous_location_flag.is_declared = true %}
                        {% endif %}
                    {% endfor %}
                    {% if previous_location_flag.is_declared and (stale_policy_db != current_policy_database or stale_policy_schema != current_policy_schema) %}
                        {% if stale_columns_raw is string %}
                            {% if stale_columns_raw.startswith('[') and stale_columns_raw.endswith(']') %}
                                {% set stale_columns_str = stale_columns_raw[1:-1] %}
                                {% set stale_columns = [] %}
                                {% for item in stale_columns_str.split(',') %}
                                    {% set clean_item = item.strip().strip('"').strip("'") %}
                                    {% if clean_item %}
                                        {% do stale_columns.append(clean_item) %}
                                    {% endif %}
                                {% endfor %}
                            {% elif stale_columns_raw %}
                                {% set stale_columns = [stale_columns_raw] %}
                            {% else %}
                                {% set stale_columns = [] %}
                            {% endif %}
                        {% elif stale_columns_raw is iterable and stale_columns_raw %}
                            {% set stale_columns = stale_columns_raw %}
                        {% else %}
                            {% set stale_columns = [] %}
                        {% endif %}
                        {% set quoted_stale_columns = [] %}
                        {% for col in stale_columns %}
                            {% do quoted_stale_columns.append('"' ~ col|replace('"','""') ~ '"') %}
                        {% endfor %}
                        {{ log("Removing stale aggregation policy " ~ stale_policy_name ~ " from declared previous location " ~ stale_policy_db ~ "." ~ stale_policy_schema ~ " on model " ~ model_schema|lower ~ "." ~ model_alias|lower, info=True) }}
                        {% if quoted_stale_columns|length > 0 %}
                            {%- call statement('unset_stale_agg_policy_statement', fetch_result=True) -%}
                                alter {{materialization}} {{model_schema|upper}}.{{model_alias}} drop aggregation policy "{{stale_policy_db|replace('"','""')}}"."{{stale_policy_schema|replace('"','""')}}"."{{stale_policy_name|upper|replace('"','""')}}" entity key ({{quoted_stale_columns|join(',')}});
                            {%- endcall -%}
                        {% else %}
                            {%- call statement('unset_stale_agg_policy_statement', fetch_result=True) -%}
                                alter {{materialization}} {{model_schema|upper}}.{{model_alias}} drop aggregation policy "{{stale_policy_db|replace('"','""')}}"."{{stale_policy_schema|replace('"','""')}}"."{{stale_policy_name|upper|replace('"','""')}}";
                            {%- endcall -%}
                        {% endif %}
                        {% set stale_result = load_result('unset_stale_agg_policy_statement')%}
                        {% if not dbt_monitorial_datagovernance.is_statement_success(stale_result['response']) %}
                            {{ log(stale_result.data, info=True) }}
                            {% do exceptions.raise_compiler_error("ERROR removing stale aggregation policy " ~ stale_policy_name ~ " from declared previous location " ~ stale_policy_db ~ "." ~ stale_policy_schema ~ " on model '" ~ model_alias|lower ~ "' ............... [" ~ stale_result["response"]|string ~ "]") %}
                        {% else %}
                            {{ log(model_alias|lower ~ ' ==> removed stale aggregation policy ' ~ stale_policy_name ~ ' from declared previous governance location ' ~ stale_policy_db ~ '.' ~ stale_policy_schema ~ ' ............... [SUCCESS]', info=True) }}
                        {% endif %}
                    {% endif %}
                {% endfor %}
            {% endif %}

            {% if _aggregation_policy_data is not none %}
                {%- set apply_policies = [] %}
                {%- set no_change_policies = [] %}
                {%- set remove_policies = [] %}


                {% if dbt_aggregation_policies|length == 0 and existing_aggrgegate_policies_for_table|length > 0 %}
                    {% for policy in existing_aggrgegate_policies_for_table %}
                        {% do remove_policies.append({ "policy_name" : policy[0], "columns" : policy[1] }) %}
                    {% endfor %}
                {% else %}

                    {% for policy in existing_aggrgegate_policies_for_table %}
                        {% set policy_name = policy[0] %}
                        {% set columns = policy[1] %}
                        {% set dbt_policy = dbt_aggregation_policies|selectattr('name','equalto',policy_name)|list %}
                        {% if dbt_policy|length == 0 %}
                            {% do remove_policies.append({ "policy_name" : policy_name, "columns" : columns}) %}
                        {% endif %}
                    {% endfor %}

                    {% for policy in dbt_aggregation_policies %}
                        {% set policy_name = policy["name"] %}
                        {% if "entity_keys" in policy %}
                            {% set columns = policy["entity_keys"] %}
                        {% else %}
                            {% set columns = [] %}
                        {% endif %}

                        {% set existing_policies_for_table = existing_aggrgegate_policies_for_table|selectattr('0','equalto', policy_name)|list %}
                        {% if existing_policies_for_table|length == 0 %}
                            {% do apply_policies.append({ "policy_name" : policy_name, "columns" : columns }) %}
                        {% else %}
                            {% set found_matching_existing_policy = false %}
                            {% for existing_policy in existing_policies_for_table %}
                                {% set existing_policy_columns = existing_policy[1] %}
                                {% if columns|sort == existing_policy_columns|sort %}
                                    {% set found_matching_existing_policy = true %}
                                    {% break %}
                                {% endif %}
                            {% endfor %}
                            {% if not found_matching_existing_policy %}
                                {% do apply_policies.append({ "policy_name" : policy_name, "columns" : columns }) %}
                            {% else %}
                                {% do no_change_policies.append({ "policy_name" : policy_name, "columns" : columns }) %}
                            {% endif %}
                        {% endif %}
                    {% endfor %}

                    {% for policy in existing_aggrgegate_policies_for_table %}
                        {% set policy_name = policy[0] %}
                        {% set columns = policy[1] %}
                        {% set dbt_policies = dbt_aggregation_policies|selectattr('name','equalto',policy_name)|list %}
                        {% if dbt_policies|length == 0 %}
                            {% do remove_policies.append({ "policy_name" : policy_name, "columns" : columns }) %}
                        {% else %}
                            {% for dbt_policy in dbt_policies %}
                                {% if "entity_keys" in dbt_policy %}
                                    {% set dbt_policy_columns = dbt_policy["entity_keys"] %}
                                {% else %}
                                    {% set dbt_policy_columns = [] %}
                                {% endif %}
                                {% if columns|sort != dbt_policy_columns|sort %}
                                    {% do remove_policies.append({ "policy_name" : policy_name, "columns" : columns }) %}
                                {% endif %}
                            {% endfor %}
                        {% endif %}
                    {% endfor %}
                {% endif %}

                {% for policy in remove_policies %}
                    {% set policy_name = policy["policy_name"] %}
                    {% set column_names = policy["columns"] %}
                    {{ dbt_monitorial_datagovernance.drop_aggregation_policy(materialization, model_schema, model_alias, policy_name, column_names)}}
                {% endfor %}

                {% for policy in apply_policies %}
                    {% set policy_name = policy["policy_name"] %}
                    {% set column_names = policy["columns"] %}
                    {{ dbt_monitorial_datagovernance.add_aggregation_policy(materialization, model_schema, model_alias, policy_name, column_names)}}
                {% endfor %}
            {% elif  existing_aggrgegate_policies_for_table|length > 0 %}
                {% for policy in existing_aggrgegate_policies_for_table %}
                    {% set policy_name = policy[0] %}
                    {% set columns = policy[1] %}
                    {{ dbt_monitorial_datagovernance.drop_aggregation_policy(materialization, model_schema, model_alias, policy_name, columns)}}
                {% endfor %}
            {% endif %}
        {% endif %}
    {% endif %}
{% endmacro %}