from pathlib import Path
import json, shutil, subprocess

root = Path(__file__).resolve().parents[1]
generator = root / 'tools/create_project.py'
text = generator.read_text(encoding='utf-8')
text = text.replace("'MARKETING_VERSION':'0.1.0','CURRENT_PROJECT_VERSION':'1'", "'MARKETING_VERSION':'0.2.0','CURRENT_PROJECT_VERSION':'2'")
text = text.replace("'#172E29'", "'#0E1C18'").replace("'#D5EC8B'", "'#D9BD7E'")
generator.write_text(text, encoding='utf-8')
subprocess.run(['python', str(generator)], check=True)
emblem = root / 'CashAlfarouk/Assets.xcassets/AppEmblem.imageset'
emblem.mkdir(exist_ok=True)
shutil.copyfile(emblem.parent / 'AppIcon.appiconset/AppIcon.png', emblem / 'emblem.png')
(emblem / 'Contents.json').write_text(json.dumps({'images':[{'idiom':'universal','filename':'emblem.png'}],'info':{'author':'xcode','version':1}}))
