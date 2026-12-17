from pathlib import Path
from secrets import token_urlsafe
folder=Path('.local')
folder.mkdir(mode=0o700,exist_ok=True)
for user in 'postgres owner_sales owner_supply dev analyst1 analyst2 analyst3 security admin'.split():
    path=folder/user
    if not path.exists():
        path.touch(mode=0o600,exist_ok=False)
        path.write_text(token_urlsafe(24))
