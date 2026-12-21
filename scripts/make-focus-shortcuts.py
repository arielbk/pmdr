#!/usr/bin/env python3
"""Regenerate the signed Shortcuts the menubar app bundles for Focus mode.

Writes apps/menubar/Resources/Shortcuts/pmdr Focus {On,Off}.shortcut, each a
single "Set Focus: Do Not Disturb" action. pmdr runs them by name, so keep the
names in step with FocusModeShortcuts in FocusModeController.swift.

Signing goes through Apple's servers and can take a couple of minutes.
"""
import os
import plistlib
import subprocess
import tempfile

OUT = os.path.join(os.path.dirname(__file__), "..", "apps", "menubar", "Resources", "Shortcuts")


def workflow(enabled: bool) -> dict:
    return {
        "WFWorkflowMinimumClientVersion": 900,
        "WFWorkflowMinimumClientVersionString": "900",
        "WFWorkflowClientVersion": "2302.0.4",
        "WFWorkflowIcon": {"WFWorkflowIconStartColor": 4282601983, "WFWorkflowIconGlyphNumber": 59511},
        "WFWorkflowImportQuestions": [],
        "WFWorkflowTypes": [],
        "WFWorkflowInputContentItemClasses": [],
        "WFWorkflowOutputContentItemClasses": [],
        "WFWorkflowHasOutputFallback": False,
        "WFQuickActionSurfaces": [],
        "WFWorkflowActions": [{
            "WFWorkflowActionIdentifier": "is.workflow.actions.dnd.set",
            "WFWorkflowActionParameters": {
                "Enabled": 1 if enabled else 0,
                "Operation": "Turn",
                "FocusModes": {
                    "Identifier": "com.apple.donotdisturb.mode.default",
                    "DisplayString": "Do Not Disturb",
                },
                "AssertionType": "Turned Off",
            },
        }],
    }


os.makedirs(OUT, exist_ok=True)
with tempfile.TemporaryDirectory() as tmp:
    for enabled, name in ((True, "pmdr Focus On"), (False, "pmdr Focus Off")):
        unsigned = os.path.join(tmp, f"{name}.shortcut")
        with open(unsigned, "wb") as f:
            plistlib.dump(workflow(enabled), f, fmt=plistlib.FMT_BINARY)
        signed = os.path.join(OUT, f"{name}.shortcut")
        subprocess.run(["shortcuts", "sign", "--mode", "anyone", "--input", unsigned, "--output", signed], check=True)
        os.chmod(signed, 0o644)
        print("wrote", signed)
