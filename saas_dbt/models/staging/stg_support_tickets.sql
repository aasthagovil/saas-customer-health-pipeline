{{ config(materialized='view') }}

WITH raw_data AS (
    SELECT
        ticket_id,
        customer_id,
        created_at,
        TRIM(ticket_title) AS ticket_title,
        COALESCE(TRIM(ticket_body), '') AS ticket_body,
        loaded_at,
        ROW_NUMBER() OVER (PARTITION BY ticket_id ORDER BY loaded_at DESC) AS row_num
    FROM {{ source('raw_saas', 'support_tickets') }}
    WHERE ticket_id IS NOT NULL
)

SELECT
    ticket_id,
    customer_id,
    created_at,
    ticket_title,
    ticket_body
FROM raw_data
WHERE row_num = 1