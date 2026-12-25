import json

from django.http import HttpResponse
from django.test import RequestFactory, SimpleTestCase

from budget.middleware import ApiOnlyMiddleware


class ApiOnlyMiddlewareTests(SimpleTestCase):
    def setUp(self):
        self.middleware = ApiOnlyMiddleware(lambda request: HttpResponse("passed"))
        self.factory = RequestFactory()

    def test_api_and_static_requests_continue_to_their_handlers(self):
        for path in ("/api/v1/csrf/", "/static/css/pmms.css"):
            with self.subTest(path=path):
                response = self.middleware(self.factory.get(path))
                self.assertEqual(response.status_code, 200)
                self.assertEqual(response.content, b"passed")

    def test_website_routes_return_json_404(self):
        for path in ("/", "/dashboard/", "/admin/"):
            with self.subTest(path=path):
                response = self.middleware(self.factory.get(path))
                self.assertEqual(response.status_code, 404)
                self.assertEqual(
                    json.loads(response.content), {"error": "Not found."}
                )
