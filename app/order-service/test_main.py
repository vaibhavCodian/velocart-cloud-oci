import os
import unittest

os.environ["SKIP_EXTERNAL_CONNECTIONS"] = "1"

from fastapi.testclient import TestClient
from main import CreateOrderRequest, app


class OrderServiceUnitTests(unittest.TestCase):
    def setUp(self):
        self.client = TestClient(app)

    def test_healthz_endpoint(self):
        response = self.client.get("/healthz")
        self.assertEqual(response.status_code, 200)
        payload = response.json()
        self.assertEqual(payload["status"], "healthy")
        self.assertEqual(payload["service"], "order-service")
        self.assertEqual(payload["oci_tenancy"], "vaibhavCodian")

    def test_create_order_request_schema(self):
        order = CreateOrderRequest(
            customer_email="vaibhavshukla.try@gmail.com",
            sku="VC-GPU-H100",
            quantity=2,
        )
        self.assertEqual(order.sku, "VC-GPU-H100")
        self.assertEqual(order.quantity, 2)


if __name__ == "__main__":
    unittest.main()
