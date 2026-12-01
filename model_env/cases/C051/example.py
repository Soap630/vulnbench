from pathlib import Path

result = client.execute_dofile(Path("summary.do"), "quarterly-01")
print(result, events)
