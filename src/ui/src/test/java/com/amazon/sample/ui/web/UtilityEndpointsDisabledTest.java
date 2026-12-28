/*
 * Copyright Amazon.com, Inc. or its affiliates. All Rights Reserved.
 * SPDX-License-Identifier: MIT-0
 *
 * Permission is hereby granted, free of charge, to any person obtaining a copy of this
 * software and associated documentation files (the "Software"), to deal in the Software
 * without restriction, including without limitation the rights to use, copy, modify,
 * merge, publish, distribute, sublicense, and/or sell copies of the Software, and to
 * permit persons to whom the Software is furnished to do so.
 *
 * THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED,
 * INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A
 * PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT
 * HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION
 * OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE
 * SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
 */

package com.amazon.sample.ui.web;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.reactive.AutoConfigureWebTestClient;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.web.reactive.server.WebTestClient;

@SpringBootTest
@AutoConfigureWebTestClient
class UtilityEndpointsDisabledTest {

  @Autowired
  private WebTestClient client;

  @ParameterizedTest
  @ValueSource(
    strings = {
      "/proxy/orders",
      "/proxy/carts/any",
      "/proxy/checkout/any",
      "/proxy/catalog/products",
      "/utility/stress/1",
      "/utility/status/200",
      "/utility/headers",
      "/utility/store/1",
      // last: if this one were open, it would stop the test run
      "/utility/panic",
    }
  )
  void getEndpointsAreClosedByDefault(String path) {
    client.get().uri(path).exchange().expectStatus().isNotFound();
  }

  @ParameterizedTest
  @ValueSource(
    strings = {
      "/utility/health/down",
      "/utility/health/up",
      "/utility/echo",
      "/utility/store",
    }
  )
  void postEndpointsAreClosedByDefault(String path) {
    client
      .post()
      .uri(path)
      .bodyValue("test")
      .exchange()
      .expectStatus()
      .isNotFound();
  }

  @Test
  void storeStillWorks() {
    client.get().uri("/catalog").exchange().expectStatus().isOk();
  }
}
