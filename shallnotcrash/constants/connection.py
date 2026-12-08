# shallnotcrash/constants/connection.py
import os

class FGConnectionConstants:
    """Shared constants for FlightGear connections."""

    # Override when the app runs in a container and FlightGear is on the host.
    DEFAULT_HOST = os.environ.get("FG_TELNET_HOST", "localhost")
    DEFAULT_PORT = int(os.environ.get("FG_TELNET_PORT", "5500"))
    DEFAULT_TELNET_CONFIG = f"socket,out,10,{DEFAULT_HOST},{DEFAULT_PORT},udp"