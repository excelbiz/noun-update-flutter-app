"""Static wiring checks. These do not replace PHP, database or device tests."""
from pathlib import Path
root=Path(__file__).resolve().parents[2]
def read(path):
    return (root/path).read_text()
service=read('backend/public_html/nu-mobile/semester-learning/service.php')
router=read('backend/public_html/api/central/index.php')
app=read('lib/core/api_client.dart')
assert "setting_key='current_semester'" in service
assert "public const PRICE = 200000" in service
assert "nu_learning_terms" in service and "nu_learning_enrolments" in service
for route in ['current','catalogue','enrol','status','lessons','activate','request','video','check']:
    assert '/semester-learning/'+route in router, route
assert "route.startsWith('/semester-learning/')" in app
assert 'nu_learning_terms' in read('backend/sql/semester-learning-wallet.sql')
assert 'CREATE TABLE IF NOT EXISTS nu_learning_terms' not in read('backend/sql/semester-learning.sql')
print('Semester learning static contract checks passed.')

assert 'FreeLectureCentre(api:api' in read('lib/screens/live_portal.dart')
assert 'semesterPriceLabel' in read('lib/screens/semester_learning.dart')
assert '₦7,000' not in read('lib/screens/semester_learning.dart')
assert "nu_yt_list($db,'mobile',$_GET,24)" in read('backend/public_html/api/youtube-lectures.php')
