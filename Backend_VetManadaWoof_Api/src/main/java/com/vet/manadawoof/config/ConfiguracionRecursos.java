package com.vet.manadawoof.config;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Configuration;
import org.springframework.web.servlet.config.annotation.ResourceHandlerRegistry;
import org.springframework.web.servlet.config.annotation.WebMvcConfigurer;

@Configuration
public class ConfiguracionRecursos implements WebMvcConfigurer {

    @Value("${app.upload.dir:C:/Users/edgar/Desktop/archivos/}")
    private String uploadDir;

    @Override
    public void addResourceHandlers(ResourceHandlerRegistry registro) {
        String normalizedDir = uploadDir.endsWith("/") || uploadDir.endsWith("\\") ? uploadDir : uploadDir + "/";
        registro.addResourceHandler("/archivos/**").addResourceLocations(
                "file:" + normalizedDir);
    }

}
