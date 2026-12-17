import os
import time
import requests
import snowflake.connector
from dotenv import load_dotenv

# Load credentials from .env
load_dotenv()

API_URL = "https://api.github.com/repos/dbt-labs/dbt-core/issues"
MAX_PAGES = 2
PER_PAGE = 25


def fetch_tickets():
    """Pulls paginated issues from the GitHub REST API with rate-limit handling."""
    headers = {"Accept": "application/vnd.github+json"}
    github_token = os.getenv("GITHUB_TOKEN")
    if github_token:
        headers["Authorization"] = f"Bearer {github_token}"

    tickets = []
    page = 1

    while page <= MAX_PAGES:
        print(f"Fetching page {page} from REST API...")
        response = requests.get(
            API_URL,
            headers=headers,
            params={"state": "all", "per_page": PER_PAGE, "page": page},
            timeout=30,
        )

        # Handle API rate limits (HTTP 429)
        if response.status_code == 429:
            wait_seconds = int(response.headers.get("Retry-After", 60))
            print(f"Rate limit hit. Pausing for {wait_seconds} seconds...")
            time.sleep(wait_seconds)
            continue

        response.raise_for_status()
        data = response.json()

        if not data:
            break

        for item in data:
            # Skip pull requests (GitHub's issues endpoint includes PRs)
            if "pull_request" in item:
                continue

            tickets.append((
                item["id"],
                item["user"]["login"],                  # Maps to customer_id
                item["created_at"].replace("Z", ""),    # Maps to created_at
                item["title"] or "",                    # Maps to ticket_title
                (item["body"] or "")[:2000],            # Truncate very long bodies
            ))

        page += 1

    print(f"Fetched {len(tickets)} support tickets.")
    return tickets


def load_to_snowflake(tickets):
    """Connects to Snowflake and inserts raw tickets into RAW.SUPPORT_TICKETS."""
    if not tickets:
        print("No tickets to load.")
        return

    conn = snowflake.connector.connect(
        account=os.getenv("SNOWFLAKE_ACCOUNT"),
        user=os.getenv("SNOWFLAKE_USER"),
        password=os.getenv("SNOWFLAKE_PASSWORD"),
        warehouse=os.getenv("SNOWFLAKE_WAREHOUSE"),
        database=os.getenv("SNOWFLAKE_DATABASE"),
        schema=os.getenv("SNOWFLAKE_SCHEMA"),
        role=os.getenv("SNOWFLAKE_ROLE"),
    )

    try:
        cursor = conn.cursor()
        insert_sql = """
            INSERT INTO SAAS_ANALYTICS_DB.RAW.SUPPORT_TICKETS
                (ticket_id, customer_id, created_at, ticket_title, ticket_body)
            VALUES (%s, %s, %s, %s, %s)
        """
        cursor.executemany(insert_sql, tickets)
        print(f"Successfully loaded {cursor.rowcount} rows into RAW.SUPPORT_TICKETS!")
    finally:
        cursor.close()
        conn.close()


if __name__ == "__main__":
    raw_tickets = fetch_tickets()
    load_to_snowflake(raw_tickets)cd saas_dbt