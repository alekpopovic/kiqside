import unittest
from unittest.mock import Mock
from kiqside import Client


class ClientTest(unittest.TestCase):
    def test_openapi(self):
        client = Client("https://example.org", "fixture")
        client._request = Mock()
        client.openapi()
        client._request.assert_called_once_with("GET", "/openapi.json")

    def test_paths_and_authorization(self):
        client = Client("https://example.org", "fixture")
        client.transport = Mock()
        conn = client.transport.return_value
        res = conn.getresponse.return_value
        res.status, res.read.return_value = 200, b'{"ok":true}'
        res.headers.get_content_type.return_value = "application/json"
        self.assertTrue(client.signal("x y", "done")["ok"])
        conn.request.assert_called_with("POST", "/workflows/x%20y/signals/done",
                                        headers={"Authorization": "Bearer fixture", "X-Kiqside-Client": "api"})
        res.status = 302
        with self.assertRaises(RuntimeError):
            client.health()
        self.assertNotIn("Authorization", conn.request.call_args.kwargs["headers"])
        with self.assertRaises(ValueError):
            client.job("..")
        with self.assertRaises(ValueError):
            Client("http://example.org")
