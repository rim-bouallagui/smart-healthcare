package tn.enicar.health.soap_service.ws;

import org.springframework.boot.web.servlet.ServletRegistrationBean;
import org.springframework.context.ApplicationContext;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.core.io.ClassPathResource;
import org.springframework.ws.config.annotation.EnableWs;
import org.springframework.ws.transport.http.MessageDispatcherServlet;
import org.springframework.ws.wsdl.wsdl11.DefaultWsdl11Definition;
import org.springframework.xml.xsd.SimpleXsdSchema;
import org.springframework.xml.xsd.XsdSchema;

@EnableWs
@Configuration
public class WebServiceConfig {

    @Bean
    public ServletRegistrationBean<MessageDispatcherServlet> cnamDispatcherServlet(ApplicationContext ctx) {
        MessageDispatcherServlet servlet = new MessageDispatcherServlet();
        servlet.setApplicationContext(ctx);
        servlet.setTransformWsdlLocations(true);
        return new ServletRegistrationBean<>(servlet, "/ws/*");
    }

    @Bean
    public XsdSchema cnamSchema() {
        return new SimpleXsdSchema(new ClassPathResource("xsd/cnam.xsd"));
    }

    // Bean "cnam" => WSDL disponible sur /ws/cnam.wsdl
    @Bean(name = "cnam")
    public DefaultWsdl11Definition cnamWsdl(XsdSchema cnamSchema) {
        DefaultWsdl11Definition wsdl = new DefaultWsdl11Definition();
        wsdl.setPortTypeName("CnamPort");
        wsdl.setLocationUri("/ws");
        wsdl.setTargetNamespace("http://enicar.tn/health/cnam");
        wsdl.setSchema(cnamSchema);
        return wsdl;
    }
}
