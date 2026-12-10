"""Reject inconsistent release inputs before native compilation."""
from pathlib import Path
import re

root = Path(__file__).resolve().parents[1]
version = (root / 'VERSION').read_text().strip()
if not re.fullmatch(r'\d+\.\d+\.\d+', version):
    raise SystemExit('Niepoprawny plik VERSION')
project = (root / 'project.yml').read_text()
release = (root / 'Shared/AppRelease.swift').read_text()
if not re.search(r"MARKETING_VERSION:\s*['\"]?" + re.escape(version) + r"['\"]?\s*(?:\n|$)", project):
    raise SystemExit('project.yml ma inny numer wydania niż VERSION')
if f'sourceVersion = "{version}"' not in release:
    raise SystemExit('AppRelease.swift ma inny numer wydania niż VERSION')
for relative in ['ELEKTROVOLT/App.swift', 'ELEKTROVOLT/IPAddressPlanEditor.swift', 'Shared/IPAddressPlan.swift', 'ELEKTROVOLT/WorkHoursView.swift', 'ELEKTROVOLT/WorkHoursPDF.swift',
                 'ELEKTROVOLT/PlannerCalendarView.swift', 'ELEKTROVOLT/NoteSharing.swift',
                 'ELEKTROVOLT/EstimateNumberField.swift', 'Shared/TaskOrder.swift',
                 'ELEKTROVOLTWidget/ElektrovoltWidget.swift', 'UITests/ReleaseFlowsTests.swift']:
    if not (root / relative).is_file():
        raise SystemExit('Brak źródła w katalogu głównym projektu: ' + relative)
print('Źródła wydania EV app iOS ' + version + ': zgodne numery i wymagane pliki')
