import json
from datetime import date, datetime, timedelta, timezone

from attribution.dashboard_data import app_store, take_home


def test_store_separates_product_page_and_list_downloads(tmp_path):
    def row(day, metric, count):
        return dict(date=day, metric=metric, source='search', device='iPhone', count=count)

    report = tmp_path / 'store.json'
    report.write_text(json.dumps({'rows': [
        row('2025-03-01', 'downloads', 3),
        row('2025-03-01', 'listDownloads', 3),
        row('2025-03-02', 'pageViews', 10),
        row('2025-03-02', 'downloads', 5),
        row('2025-03-02', 'pageDownloads', 2),
        row('2025-03-02', 'listDownloads', 3),
    ]}))
    all_time = app_store(report, None)
    assert all_time['totals']['downloads'] == 8
    assert all_time['byDevice'][0]['listDownloads'] == 6
    assert all_time['bySource'][0]['pageDownloads'] == 2
    recent = app_store(report, date(2025, 3, 2))
    assert recent['totals']['downloads'] == 5
    assert recent['totals']['pageViews'] == 10
    assert recent['totals']['pageDownloads'] == 2


def test_estimates_stay_provisional_after_stable_payouts_and_refunds(tmp_path):
    today = datetime.now(timezone.utc).date()
    start = today - timedelta(days=5)

    def report_row(day, units, amount):
        return dict(date=day.isoformat(), territory='US', purchases=units, proceedsUSD=amount)

    def purchase(day, country='USA'):
        noon = datetime(day.year, day.month, day.day, 12, tzinfo=timezone.utc)
        return dict(day=day, purchased_at=int(noon.timestamp() * 1000), storefront=country)

    yesterday = today - timedelta(days=1)
    rows = [report_row(start + timedelta(days=i), 1, 7) for i in range(3)]
    rows += [report_row(today - timedelta(days=2), 1, 8.49), report_row(yesterday, -1, -7)]
    report = tmp_path / 'proceeds.json'
    report.write_text(json.dumps({'through': yesterday.isoformat(), 'rows': rows}))
    amounts = take_home(report, [purchase(yesterday, 'CAN'), purchase(today)], today, today, start)
    assert amounts['unmatchedPurchases'] == 1
    assert amounts['estimatedPurchases'] == 1
    assert amounts['today'] == {'amount': 8.49, 'estimated': True}
    assert amounts['yesterday'] == {'amount': 0, 'estimated': False}
    assert amounts['allTime'] == {'amount': 30.98, 'estimated': True}
