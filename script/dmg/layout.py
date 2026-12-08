"""Set a deterministic Finder layout without controlling Finder."""
import sys
from pathlib import Path
from ds_store import DSStore
from mac_alias import Alias

volume = Path(sys.argv[1])
with DSStore.open(str(volume/'.DS_Store'), 'w+') as store:
    store['.']['vSrn'] = ('long', 1)
    store['.']['bwsp'] = {
        'ShowStatusBar': False, 'ShowToolbar': False, 'ShowSidebar': False,
        'ShowPathbar': False, 'ShowTabView': False, 'ContainerShowSidebar': False,
        'PreviewPaneVisibility': False, 'WindowBounds': '{{180, 160}, {680, 500}}',
    }
    store['.']['icvp'] = {
        'viewOptionsVersion': 1, 'backgroundType': 2,
        'backgroundImageAlias': Alias.for_file(str(volume/'.background/background.png')).to_bytes(),
        'iconSize': 96.0, 'textSize': 13.0, 'gridSpacing': 100.0,
        'arrangeBy': 'none', 'labelOnBottom': True, 'showItemInfo': False,
        'showIconPreview': True, 'gridOffsetX': 0.0, 'gridOffsetY': 0.0,
        'scrollPositionX': 0.0, 'scrollPositionY': 0.0,
    }
    store['.']['icvl'] = ('type', b'icnv')
    store['CooLajz ScreenSaver.app']['Iloc'] = (180, 205)
    store['Applications']['Iloc'] = (500, 205)
